import Foundation
import CryptoKit

// Optional test against your own deployment, using an independent disposable pair.
@main struct RelayTest {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2, CommandLine.arguments[1].hasPrefix("https://") else { exit(2) }
        let origin = CommandLine.arguments[1]
        let mac = CompanionTransport.credential(), phone = CompanionTransport.credential()
        func send(_ key:String, _ route:String, _ data:CompanionState = .init()) async throws -> CompanionState {
            var req = URLRequest(url:URL(string:origin+"/v1/"+route)!,timeoutInterval:10)
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            req.httpBody = try JSONEncoder().encode(data)
            let (body,response) = try await URLSession.shared.data(for:req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(CompanionState.self,from:body)
        }
        let stream = LiveSession()
        let phoneSignal = LiveSession()
        let local = NearbyReceiver()
        defer { phoneSignal.stop(); stream.stop(); local.stop() }
        var latest:CompanionState?
        var received = Date()
        var ready = false
        func wait(_ until:()->Bool) async throws {
            for _ in 0..<500 {
                if until() { return }
                try await Task.sleep(for:.milliseconds(20))
            }
            throw URLError(.timedOut)
        }
        do {
            let offer = try await send(phone,"offer")
            let pair = try await send(mac,"claim",.init(code:offer.code,nearby:true))
            local.configure(pair.nearbyKey)
            local.apply = { state, _ in
                guard state.supersedes(latest) else { return false }
                latest = state
                return true
            }
            stream.start(origin:origin,token:mac) { state in
                guard let state else { ready = true; return }
                if state.supersedes(latest) { latest = state; received = Date() }
            }
            try await wait { ready && local.ready }
            let now = Int(Date().timeIntervalSince1970)
            let began = Date()
            let reply = try await send(phone,"publish",.init(mode:"Test",started:now,version:1,nearby:true))
            try await wait { latest?.version == 1 }
            guard latest?.started == now, let key = NearbyWire.key(reply.nearbyKey) else { throw URLError(.cannotDecodeContentData) }
            print("Cloud lock to Swift socket",Int(received.timeIntervalSince(began)*1000),"ms")
            try await Task.sleep(for:.seconds(1))
            let direct = Date()
            let ok = await NearbySend.send(.init(version:2),key:key)
            guard ok, latest?.started == nil, latest?.version == 2 else { throw URLError(.notConnectedToInternet) }
            print("Direct unlock using provisioned pair",Int(-direct.timeIntervalSinceNow*1000),"ms")
            let old = try await send(mac,"state")
            guard !old.supersedes(latest), old.version == 1 else { throw URLError(.badServerResponse) }
            local.stop()
            let fallback = Date()
            let next = CompanionState(mode:"Test",started:now,version:3)
            if !(await NearbySend.send(next,key:key)) { _ = try await send(phone,"publish",next) }
            try await wait { latest?.version == 3 }
            print("Unavailable nearby receiver to Swift socket",Int(received.timeIntervalSince(fallback)*1000),"ms")
            var wakes = 0
            phoneSignal.start(origin:origin,token:phone) { _ in wakes += 1 }
            try await wait { wakes == 1 }
            let requested = Date()
            _ = try await send(mac,"release",.init(started:now,version:3))
            try await wait { wakes == 2 }
            let request = try await send(phone,"pending-release")
            let start = Date(timeIntervalSince1970:Double(now))
            guard request.releases(start:start,first:3,latest:3),
                  !request.releases(start:start,first:5,latest:5),
                  !request.releases(start:start+1,first:3,latest:3) else { throw URLError(.badServerResponse) }
            print("Emergency request through phone channel and verified fetch",Int(-requested.timeIntervalSinceNow*1000),"ms")
            let end = Date()
            _ = try await send(phone,"publish",.init(version:4))
            try await wait { latest?.version == 4 && latest?.started == nil }
            print("Cloud unlock to Swift socket",Int(received.timeIntervalSince(end)*1000),"ms")
        } catch {
            _ = try? await send(phone,"unpair")
            print("Relay check failed:",error.localizedDescription)
            exit(1)
        }
        _ = try await send(phone,"unpair")
        print("Synthetic test pair removed.")
    }
}
