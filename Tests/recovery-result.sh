#!/bin/sh
# Compile the production recovery delegate against an inert stand-in. Never open Messages.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
cat <<'SWIFT'
import Foundation
import Combine
private protocol FakeServiceDelegate: AnyObject {}
@MainActor private final class FakeService {
    enum Kind { case composeMessage }
    static var available = true
    static var mostRecent: FakeService?
    weak var delegate: FakeServiceDelegate?
    var recipients: [String]?
    var performed = 0
    init?(named: Kind) { if !Self.available {return nil}; Self.mostRecent = self }
    func canPerform(withItems items:[Any]) -> Bool { !items.isEmpty }
    func perform(withItems items:[Any]) { performed += 1 }
}
SWIFT
sed -n '/^@MainActor private final class Messenger:/,/^}/p' Mac/PuckMac.swift | sed 's/NSSharingService/FakeService/g'
cat <<'SWIFT'
@main struct Test {
    @MainActor static func main() {
        let sender = Messenger()
        var unlocks = 0
        let contacts = ["+16135550111","+16135550112"]
        sender.compose(to:[]) { unlocks += 1 }
        precondition(FakeService.mostRecent == nil)
        FakeService.available = false
        sender.compose(to:contacts) { unlocks += 1 }
        precondition(!sender.composing && unlocks == 0)
        FakeService.available = true
        sender.compose(to:contacts) { unlocks += 1 }
        let draft = FakeService.mostRecent!
        precondition(draft.recipients == contacts && draft.performed == 1 && unlocks == 0)
        sender.sharingService(draft,didFailToShareItems:[],error:CancellationError())
        precondition(!sender.composing && unlocks == 0)
        sender.compose(to:contacts) { unlocks += 1 }
        let retry = FakeService.mostRecent!
        sender.cancel()
        sender.sharingService(retry,didShareItems:[])
        precondition(unlocks == 0)
        sender.compose(to:contacts) { unlocks += 1 }
        let sent = FakeService.mostRecent!
        sender.sharingService(draft,didShareItems:[])
        precondition(unlocks == 0)
        sender.sharingService(sent,didShareItems:[])
        sender.sharingService(sent,didShareItems:[])
        precondition(unlocks == 1 && !sender.composing)
        print("Mock Messages passed: two recipients, unavailable, draft, cancel, failure, stale reply, success and duplicate reply.")
    }
}
SWIFT
} >"$tmp/Test.swift"
! grep -q NSSharingService "$tmp/Test.swift" || exit 1
xcrun swiftc -swift-version 5 -j 1 -parse-as-library Puck/CompanionTransport.swift Puck/NearbySession.swift "$tmp/Test.swift" -o "$tmp/test"
"$tmp/test"
