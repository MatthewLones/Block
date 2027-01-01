#!/bin/sh
# Exercise the actual setup loop with a synthetic clock and disposable mock service.
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -f "$dir/Test.swift" "$dir/check"; rmdir "$dir"' EXIT
{
cat <<'SWIFT'
import Foundation
typealias NSImage = String
enum DesktopQR { static func image(_ code: String) -> String? { code } }
struct CompanionState {
    var code: String?
    var nearby: Bool?
}
enum CompanionTransport {
    struct Issue: Error { let status: Int; let reason: String }
}
@MainActor final class Fixture {
    var paired = false, busy = false
    var status = "", time = 0, issued = 0, calls = 0
    var draws: [String] = []
    func prepareKey() throws -> String { "local" }
    func connected(_ reply: CompanionState, key: String) throws { paired = true }
    func tick(_ d: Duration) async throws { time += Int(d.components.seconds); precondition(time < 700) }
    func call(_ route: String, token: String, body: CompanionState = .init()) async throws -> CompanionState {
        calls += 1
        if route == "desktop" {
            issued += 1
            if issued == 1 { throw URLError(.notConnectedToInternet) }
            if issued == 4 { throw CompanionTransport.Issue(status:409, reason:"Already paired") }
            return .init(code:"invite-\(issued)")
        }
        precondition(route == "state")
        if issued < 4 { throw CompanionTransport.Issue(status:401,reason:"Awaiting scan") }
        return .init()
    }
SWIFT
sed -n '/^    func waitForPhone(/,/^    }/p' Mac/PuckMac.swift | sed 's/CompanionTransport.call(/call(/g;s/let issued = Date()/let issued = time/;s/Date().timeIntervalSince(issued)/(time - issued)/g;s/Task.sleep(for:/tick(/g'
cat <<'SWIFT'
}
@main struct Main {
    @MainActor static func main() async {
        let f = Fixture()
        await f.waitForPhone { if let code = $0 { f.draws.append(code) } }
        precondition(f.paired && f.draws == ["invite-2","invite-3"] && f.calls < 150)
        precondition(f.time >= 550 && f.time < 600)
        print("Offline retry, two automatic QR renewals and pairing at the renewal boundary passed.")
    }
}
SWIFT
} > "$dir/Test.swift"
swiftc -parse-as-library "$dir/Test.swift" -o "$dir/check"
"$dir/check"
