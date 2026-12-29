#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/check.swift" "$tmp/check"; rmdir "$tmp"' EXIT
cat > "$tmp/check.swift" <<'SWIFT'
import Foundation
import ServiceManagement

@main struct FilterSetupTest {
    @MainActor static func main() throws {
        // No registration or system DNS changes in this test.
        precondition(FilterClient.needsRegistration(.notFound))
        precondition(FilterClient.needsRegistration(.notRegistered))
        precondition(!FilterClient.needsRegistration(.requiresApproval))
        precondition(!FilterClient.needsRegistration(.enabled))
        let path = "Mac/" + FilterIdentity.label + ".plist"
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let job = try PropertyListSerialization.propertyList(from:data,format:nil) as! [String:Any]
        precondition(job["Label"] as? String == FilterIdentity.label)
        precondition(job["BundleProgram"] as? String == "Contents/MacOS/BlockSiteFilter")
        precondition((job["MachServices"] as? [String:Bool])?[FilterIdentity.label] == true)
        precondition(job["AssociatedBundleIdentifiers"] as? [String] == [FilterIdentity.app])
        precondition(!FilterClient.hasHelper(in: Bundle.main.bundleURL))
        if let path = CommandLine.arguments.dropFirst().first {
            precondition(FilterClient.hasHelper(in: URL(fileURLWithPath:path)))
        }
        print("Filter registration states and bundled daemon configuration passed.")
    }
}
SWIFT
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" -j 1 Mac/FilterAPI.swift Mac/FilterClient.swift "$tmp/check.swift" -o "$tmp/check"
"$tmp/check" "$@"
