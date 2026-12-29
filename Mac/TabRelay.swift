import Foundation
import AppKit
import Darwin

// One per-user Unix socket. The native host announces only its browser PID.
// Focus flows in one direction. No access to DNS, session keys or tab data.
@MainActor final class TabRelay: ObservableObject {
    static let supported:Set<String> = ["youtube.com","youtube-nocookie.com","youtu.be","instagram.com","x.com","twitter.com"]
    @Published private(set) var browsers = Set<String>()
    @Published private(set) var problem:String?
    #if !RELAY_TEST
    private let safari = SafariLink()
    #endif
    private var safariConnected = false
    private func refreshBrowsers() {
        var next = Set(identities.values)
        if safariConnected { next.insert("com.apple.Safari") }
        if browsers != next { browsers = next }
    }
    private var listener: DispatchSourceRead?
    private var clients = [Int32:DispatchSourceRead]()
    private var identities = [Int32:String]()
    @Published private(set) var preview = false
    private var expiry:Task<Void,Never>?
    private var real = Set<String>()
    func supportedSelection(_ domains:Set<String>) -> Set<String> { domains.intersection(Self.supported) }
    func togglePreview(_ domain:String = "youtube.com") {
        guard real.isEmpty, Self.supported.contains(domain) else { return }
        expiry?.cancel()
        preview.toggle()
        publish(preview ? Set([domain] + (Rules.aliases[domain] ?? [])) : real)
        if preview {
            expiry = Task { [weak self] in
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
                if self?.preview == true { self?.togglePreview() }
            }
        }
    }
    private var blocked = Set<String>()
    private let path: String
    init(directory:URL = URL.applicationSupportDirectory.appending(path:"BlockCompanion")) {
        path = directory.appending(path:"tabs.sock").path
        #if !RELAY_TEST
        safari.onChange = { [weak self] live in
            self?.safariConnected = live
            self?.refreshBrowsers()
        }
        safari.start()
        #endif
        do {
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let attrs = try FileManager.default.attributesOfItem(atPath:directory.path)
            guard attrs[.type] as? FileAttributeType == .typeDirectory,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  let permissions = attrs[.posixPermissions] as? NSNumber, permissions.intValue & 0o077 == 0,
                  openSocket() else { throw CocoaError(.fileWriteNoPermission) }
        } catch { problem = "Can’t start the local browser connection. Quit and reopen Block." }
    }
    private func openSocket() -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let size = MemoryLayout<sockaddr_un>.size
        address.sun_len = UInt8(size)
        guard path.utf8.count < MemoryLayout.size(ofValue:address.sun_path) else { return false }
        withUnsafeMutableBytes(of:&address.sun_path) { $0.copyBytes(from:path.utf8) }
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { return false }
        var ok = false
        defer { if !ok { close(fd) } }
        if let attributes = try? FileManager.default.attributesOfItem(atPath:path) {
            guard attributes[.type] as? FileAttributeType == .typeSocket else { return false }
            let probe = socket(AF_UNIX,SOCK_STREAM,0)
            guard probe >= 0 else { return false }
            let stale = withUnsafePointer(to:&address) { ptr in
                ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
                    Darwin.connect(probe,$0,socklen_t(size)) < 0 && errno == ECONNREFUSED
                }
            }
            close(probe)
            guard stale, unlink(path) == 0 else { return false }
        }
        let bound = withUnsafePointer(to:&address) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.bind(fd,$0,socklen_t(size)) }
        }
        guard bound == 0, chmod(path,0o600) == 0, listen(fd,16) == 0, configure(fd) else { return false }
        let source = DispatchSource.makeReadSource(fileDescriptor:fd,queue:.main)
        source.setEventHandler { [weak self] in self?.acceptBrowser(fd) }
        source.setCancelHandler { close(fd) }
        listener = source
        source.resume()
        ok = true
        return true
    }
    private func configure(_ fd:Int32) -> Bool {
        var flag:Int32 = 1
        return fcntl(fd,F_SETFL,O_NONBLOCK) != -1 && fcntl(fd,F_SETFD,FD_CLOEXEC) != -1 &&
            setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&flag,socklen_t(MemoryLayout.size(ofValue:flag))) == 0
    }
    private func acceptBrowser(_ fd:Int32) {
        let peer = Darwin.accept(fd,nil,nil)
        guard peer >= 0 else { return }
        var uid:uid_t = 0, gid:gid_t = 0
        guard clients.count < 64, getpeereid(peer,&uid,&gid) == 0, uid == getuid(), configure(peer) else { close(peer); return }
        let source = DispatchSource.makeReadSource(fileDescriptor:peer,queue:.main)
        source.setEventHandler { [weak self] in self?.identify(peer) }
        source.setCancelHandler { close(peer) }
        clients[peer] = source
        source.resume()
        DispatchQueue.main.asyncAfter(deadline:.now()+5) { [weak self] in
            guard let self, self.identities[peer] == nil, self.clients[peer] as AnyObject? === source as AnyObject else { return }
            self.drop(peer)
        }
    }
    private func identify(_ fd:Int32) {
        var pid:pid_t = 0
        guard identities[fd] == nil, Darwin.read(fd,&pid,4) == 4, pid > 0 else { drop(fd); return }
        identities[fd] = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier ?? "other"
        refreshBrowsers()
        send(fd)
    }
    private func drop(_ fd:Int32) {
        clients.removeValue(forKey:fd)?.cancel()
        identities.removeValue(forKey:fd)
        refreshBrowsers()
    }
    func update(_ domains:Set<String>) {
        real = supportedSelection(domains)
        expiry?.cancel()
        if preview { preview = false }
        publish(real)
    }
    private func publish(_ next:Set<String>) {
        guard next != blocked else { return }
        blocked = next
        #if !RELAY_TEST
        safari.update(next)
        #endif
        for fd in Array(identities.keys) { send(fd) }
    }
    private func send(_ fd:Int32) {
        guard let data = try? JSONEncoder().encode(["blocked":blocked.sorted()]) else { return }
        var length = UInt32(data.count).littleEndian
        var packet = withUnsafeBytes(of:&length) { Data($0) }
        packet.append(data)
        let count = packet.withUnsafeBytes { Darwin.write(fd,$0.baseAddress,packet.count) }
        if count != packet.count { drop(fd) }
    }
}
