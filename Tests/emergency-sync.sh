#!/bin/sh
# Real phone sync logic with a temporary link, a stand-in for Screen Time,
# and a disposable Mac credential. No user app, Messages or contacts.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in https://*) ;; *) echo "Pass your HTTPS worker origin"; exit 2;; esac
tmp=$(mktemp -d /tmp/block-pair.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/Harness.swift" <<'SWIFT'
import SwiftUI
@MainActor final class Model {
    struct Contact { let phone:String }
    struct Session { var started:Date?; let mode = "Test"; var recoveryContacts:[Contact]? }
    var data = Session()
    var active:Bool { data.started != nil }
    var recovery = false
    var ends = 0
    func end(emergency:Bool) {
        precondition(emergency && active)
        ends += 1
        data.started = nil
    }
}
@main struct Harness {
    @MainActor static func main() async throws {
        let phone = MacSync()
        let mac = CompanionTransport.credential()
        let model = Model()
        func waitForRelease() async throws {
            for _ in 0..<200 {
                if !model.active { return }
                try await Task.sleep(for:.milliseconds(50))
            }
            throw URLError(.timedOut)
        }
        await phone.begin(model)
        do {
            guard let code = phone.offer else { throw URLError(.badServerResponse) }
            _ = try await CompanionTransport.call("claim",token:mac,body:.init(code:code))
            let start = Date().addingTimeInterval(-2)
            model.data.started = start
            await phone.publish(model,transition:true)
            let state = try await CompanionTransport.call("state",token:mac)
            guard state.started == Int(start.timeIntervalSince1970) else { throw URLError(.badServerResponse) }
            phone.watch(model,visible:true)
            try await Task.sleep(for:.seconds(1))
            _ = try await CompanionTransport.call("release",token:mac,body:.init(started:state.started,version:state.version))
            try await waitForRelease()
            precondition(model.ends == 1)
            phone.watch(model,visible:false)
            await phone.publish(model,transition:true)
            let ended = try await CompanionTransport.call("state",token:mac)
            precondition(ended.started == nil)
            model.data.started = start + 1
            await phone.publish(model,transition:true)
            let fresh = try await CompanionTransport.call("state",token:mac)
            phone.watch(model,visible:true)
            try await Task.sleep(for:.seconds(1))
            precondition(model.active && model.ends == 1)
            phone.watch(model,visible:false)
            _ = try await CompanionTransport.call("release",token:mac,body:.init(started:fresh.started,version:fresh.version))
            precondition(model.active)
            phone.watch(model,visible:true)
            try await waitForRelease()
            precondition(model.ends == 2)
        } catch {
            _ = await phone.disconnect()
            throw error
        }
        guard await phone.disconnect() else { throw URLError(.cannotConnectToHost) }
        print("Phone sync handled foreground unlock, returned state, rejected stale requests and recovered on activation. Temporary pair removed.")
    }
}
SWIFT
# Compile the client without its iOS view. Keep the transport and sync logic intact.
sed '/^private struct PairingDevices:/,$d; /import VisionKit/d; s/URL.applicationSupportDirectory.appending(path: "mac-session.json")/URL(fileURLWithPath: CommandLine.arguments[2])/; s/Bundle.main.object(forInfoDictionaryKey:"FriendsService") as? String ?? ""/CommandLine.arguments[1]/' Puck/MacSync.swift >"$tmp/Client.swift"
grep -q 'private let location = URL(fileURLWithPath: CommandLine.arguments\[2\])' "$tmp/Client.swift"
sed 's/Bundle.main.object(forInfoDictionaryKey: "FriendsService") as? String/CommandLine.arguments[1] as String?/' Puck/CompanionTransport.swift >"$tmp/Transport.swift"
xcrun swiftc -swift-version 5 -parse-as-library -j 1 Puck/NearbySession.swift Puck/LiveSession.swift "$tmp/"*.swift -o "$tmp/test"
"$tmp/test" "$1" "$tmp/link.json"
