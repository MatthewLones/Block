import Foundation
import CryptoKit

// Synthetic credentials only. No real device state, settings or browser interaction.
@main struct LiveSyncTest {
    @MainActor static func main() async throws {
        let secret = SymmetricKey(size:.bits256).withUnsafeBytes { Data($0).base64EncodedString() }
        let key = NearbyWire.key(secret)!
        let receiver = NearbyReceiver()
        var latest:CompanionState?
        let contacts = (0..<10).map { "+1613555010" + String($0) }
        precondition(NearbyWire.validRecipients(contacts))
        precondition(!NearbyWire.validRecipients([]))
        precondition(!NearbyWire.validRecipients(["tel:12345"]))
        precondition(!NearbyWire.validRecipients(["12345","12345"]))
        receiver.apply = { state, recipients in
            guard state.supersedes(latest) else { return false }
            precondition(recipients == (state.started == nil ? nil : contacts))
            latest = state
            return true
        }
        let blob = try NearbyWire.seal(UUID(),key:key,ack:true)
        precondition(NearbyWire.read(UUID.self,blob,key:SymmetricKey(size:.bits256),ack:true) == nil)
        precondition(NearbyWire.read(UUID.self,blob,key:key,ack:false) == nil)
        precondition(NearbyWire.read(UUID.self,Data(blob.dropLast()),key:key,ack:true) == nil)
        receiver.configure(secret)
        defer { receiver.stop() }
        try await Task.sleep(for:.seconds(2))
        let now = Int(Date().timeIntervalSince1970)
        for i in 1...4 {
            let time = Date()
            let locked = i%2 == 1
            let state = CompanionState(mode:locked ? "Study":nil,started:locked ? now:nil,version:i)
            let ok = await NearbySend.send(state,key:key,recoveryPhones:contacts,timeout:i == 1 ? 2:0.45)
            print("Nearby", i, "ready", receiver.ready,"ack",ok,"ms",Int(-time.timeIntervalSinceNow*1000))
            guard ok && latest?.version == i else { exit(1) }
        }
        let stale = await NearbySend.send(.init(mode:"Old",started:now,version:2),key:key)
        precondition(!stale && latest?.version == 4 && latest?.started == nil)
        receiver.stop()
        let fallbackStart = Date()
        let offline = await NearbySend.send(.init(version:5),key:key)
        precondition(!offline)
        print("Missing receiver fell back after",Int(-fallbackStart.timeIntervalSinceNow*1000),"ms")
    }
}
