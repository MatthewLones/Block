import Foundation
import Darwin

// The OS only routes the selected suffixes here. No logging, forwarding, URL inspection or packet capture.
final class LocalDNS {
    let port: UInt16
    private let source: DispatchSourceRead
    init?() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        var length = socklen_t(local.sin_len)
        let result = withUnsafeMutablePointer(to:&local) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
                bind(fd,$0,length) == 0 && getsockname(fd,$0,&length) == 0
            }
        }
        guard result, fcntl(fd,F_SETFL,O_NONBLOCK) == 0 else { close(fd); return nil }
        port = UInt16(bigEndian:local.sin_port)
        source = DispatchSource.makeReadSource(fileDescriptor:fd,queue:DispatchQueue(label:"Block DNS",qos:.utility))
        source.setCancelHandler { close(fd) }
        source.setEventHandler { Self.answer(fd) }
        source.resume()
    }

    deinit { source.cancel() }

    private static func answer(_ fd:Int32) {
        var buffer = [UInt8](repeating:0,count:4096)
        var peer = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to:&peer) { ptr in
            let count = ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
                recvfrom(fd,&buffer,4096,0,$0,&len)
            }
            guard count > 0, ptr.pointee.sin_addr.s_addr == INADDR_LOOPBACK.bigEndian,
                  let response = negativeReply(Array(buffer.prefix(count))) else { return }
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) { address in
                _ = response.withUnsafeBytes { sendto(fd,$0.baseAddress,response.count,0,address,len) }
            }
        }
    }

    static func negativeReply(_ data:[UInt8]) -> [UInt8]? {
        guard data.count >= 17, data[2] & 0xf8 == 0, data[4] == 0, data[5] == 1 else { return nil }
        var i = 12
        while i < data.count, data[i] != 0 {
            guard data[i] <= 63 else { return nil }
            i += Int(data[i])+1
        }
        guard i < 267, i+5 <= data.count else { return nil }
        // NXDOMAIN with the original question. No negative TTL carried into the next session.
        return [data[0],data[1],0x80 | (data[2] & 1),0x83,0,1,0,0,0,0,0,0] + Array(data[12..<(i+5)])
    }
}
