import Foundation
import Network
import CryptoKit

// Bonjour resolves just this pair, including Apple peer-to-peer Wi-Fi. No
// periodic discovery or phone background listener. The radio can stay idle.
enum NearbyWire {
    static let type = "_block-sync._udp"
    static let maxSize = 1200
    struct Packet:Codable {
        let state:CompanionState
        let reference:UUID
        let sent:Int
        // Only in authenticated local packets. Never part of the cloud/cached state.
        var recoveryPhones:[String]? = nil
    }
    static func validRecipients(_ phones:[String]) -> Bool {
        guard (1...10).contains(phones.count), Set(phones).count == phones.count else { return false }
        return phones.allSatisfy { phone in
            let digits = phone.dropFirst(phone.hasPrefix("+") ? 1 : 0).utf8
            return (5...15).contains(digits.count) && digits.allSatisfy { (48...57).contains($0) }
        }
    }
    static func key(_ encoded:String?) -> SymmetricKey? {
        guard let encoded, let bytes = Data(base64Encoded:encoded), bytes.count == 32 else { return nil }
        return SymmetricKey(data:bytes)
    }
    static func name(_ key:SymmetricKey) -> String {
        let digest = HMAC<SHA256>.authenticationCode(for:Data("block-service-v1".utf8),using:key)
        return "Block-" + digest.prefix(12).map { String(format:"%02x",$0) }.joined()
    }
    static func seal<T:Encodable>(_ value:T, key:SymmetricKey, ack:Bool) throws -> Data {
        let data = try JSONEncoder().encode(value)
        return try AES.GCM.seal(data,using:key,authenticating:Data([1,ack ? 1 : 0])).combined!
    }
    static func read<T:Decodable>(_ type:T.Type, _ data:Data?, key:SymmetricKey, ack:Bool) -> T? {
        guard let data, data.count <= maxSize,
              let box = try? AES.GCM.SealedBox(combined:data),
              let value = try? AES.GCM.open(box,using:key,authenticating:Data([1,ack ? 1 : 0])) else { return nil }
        return try? JSONDecoder().decode(type,from:value)
    }
    static func parameters() -> NWParameters {
        let options = NWParameters.udp
        options.includePeerToPeer = true
        return options
    }
}

// Each attempt owns one connection. Every completion runs on its serial queue.
final class NearbySend: @unchecked Sendable {
    private let queue = DispatchQueue(label:"Puck direct send",qos:.userInitiated)
    private var completion:CheckedContinuation<Bool,Never>?
    private let connection:NWConnection
    private init(_ endpoint:NWEndpoint) {
        connection = NWConnection(to:endpoint,using:NearbyWire.parameters())
    }
    private func finish(_ success:Bool) {
        guard let completion else { return }
        self.completion = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        completion.resume(returning:success)
    }
    static func send(_ state:CompanionState, key:SymmetricKey, recoveryPhones:[String]? = nil, timeout:Double = 0.45) async -> Bool {
        let endpoint = NWEndpoint.service(name:NearbyWire.name(key),type:NearbyWire.type,domain:"local.",interface:nil)
        let attempt = NearbySend(endpoint)
        let packet = NearbyWire.Packet(state:state,reference:UUID(),sent:Int(Date().timeIntervalSince1970),recoveryPhones:state.started == nil ? nil : recoveryPhones)
        guard let bytes = try? NearbyWire.seal(packet,key:key,ack:false), bytes.count <= NearbyWire.maxSize else { return false }
        return await withCheckedContinuation { reply in
            attempt.queue.async {
                attempt.completion = reply
                attempt.queue.asyncAfter(deadline:.now()+timeout) { attempt.finish(false) }
                attempt.connection.stateUpdateHandler = { status in
                    switch status {
                    case .ready:
                        attempt.connection.send(content:bytes,completion:.contentProcessed { error in
                            if error != nil { attempt.finish(false) }
                        })
                        attempt.connection.receiveMessage { data,_,_,_ in
                            let ack = NearbyWire.read(UUID.self,data,key:key,ack:true)
                            attempt.finish(ack == packet.reference)
                        }
                    case .failed, .cancelled: attempt.finish(false)
                    default: break
                    }
                }
                attempt.connection.start(queue:attempt.queue)
            }
        }
    }
}

#if os(macOS)
@MainActor final class NearbyReceiver {
    private var listener:NWListener?
    private var sessions:[ObjectIdentifier:NWConnection] = [:]
    private var currentKey:String?
    private var generation = 0
    private(set) var ready = false
    var onReady:((Bool)->Void)?
    var apply:((CompanionState,[String]?)->Bool)?

    func configure(_ value:String?) {
        if value == currentKey, listener != nil { return }
        stop()
        guard let key = NearbyWire.key(value) else { return }
        let options = NearbyWire.parameters()
        options.acceptLocalOnly = true
        guard let server = try? NWListener(using:options) else { return }
        currentKey = value
        listener = server
        let expected = generation
        server.service = NWListener.Service(name:NearbyWire.name(key),type:NearbyWire.type)
        server.stateUpdateHandler = { [weak self] status in
            Task { @MainActor in
                guard let self, self.generation == expected else { return }
                switch status {
                case .ready: self.ready = true; self.onReady?(true)
                case .failed, .cancelled: self.stop()
                case .waiting: self.ready = false; self.onReady?(false)
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self] client in
            Task { @MainActor in
                guard let self, self.generation == expected, self.sessions.count < 8 else { client.cancel(); return }
                self.receive(client,key:key,expected:expected)
            }
        }
        server.start(queue:.main)
    }
    func stop() {
        generation += 1
        listener?.cancel()
        listener = nil
        currentKey = nil
        for client in sessions.values { client.cancel() }
        sessions.removeAll()
        if ready { ready = false; onReady?(false) }
    }
    private func finish(_ client:NWConnection) {
        sessions.removeValue(forKey:ObjectIdentifier(client))
        client.cancel()
    }
    private func receive(_ client:NWConnection,key:SymmetricKey,expected:Int) {
        sessions[ObjectIdentifier(client)] = client
        client.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak self] in self?.finish(client) }
        client.receiveMessage { [weak self] data,_,_,_ in
            Task { @MainActor in
                guard let self, self.generation == expected, self.sessions[ObjectIdentifier(client)] != nil,
                      let packet = NearbyWire.read(NearbyWire.Packet.self,data,key:key,ack:false),
                      abs(Date().timeIntervalSince1970 - Double(packet.sent)) < 30,
                      let version = packet.state.version, version > 0,
                      packet.state.nearbyKey == nil, packet.state.code == nil,
                      self.apply?(packet.state,packet.recoveryPhones) == true,
                      let ack = try? NearbyWire.seal(packet.reference,key:key,ack:true)
                else { self?.finish(client); return }
                client.send(content:ack,completion:.contentProcessed { [weak self] _ in
                    Task { @MainActor in self?.finish(client) }
                })
            }
        }
    }
}
#endif
