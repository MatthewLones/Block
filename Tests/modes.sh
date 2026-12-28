#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  cat <<'SWIFT'
import Foundation
// Exercise the app's actual storage and switching logic without Screen Time permission.
struct FamilyActivitySelection: Codable {
    let includeEntireCategory: Bool
    var applicationTokens: Set<Int> = []
    var categoryTokens: Set<Int> = []
    var webDomainTokens: Set<Int> = []
}
struct CategoryGroup: Codable { let id: Int }
SWIFT
  sed -n '/^struct Session:/,/^enum Scan:/{ /^enum Scan:/!p; }' Block/Model.swift
  cat <<'SWIFT'
var legacy = BlockData()
legacy.block = Data([1,2])
legacy.spare = Data([3,4])
legacy.welcomed = true
legacy.selection.categoryTokens = [2]
legacy.groups = [CategoryGroup(id: 2)]
legacy.history = [Session(start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 200), emergency: false)]
let old = try JSONEncoder().encode(legacy)
precondition(!String(decoding: old, as: UTF8.self).contains("modeName"))
var data = try JSONDecoder().decode(BlockData.self, from: old)
precondition(data.mode == "Home" && data.modeNames == ["Home"])
precondition(!data.permits("home") && data.permits("Home", renaming: true))
precondition(!data.permits("") && !data.permits(String(repeating: "x", count: 25)))
data.beginMode("Work")
data.modeEmoji = "☕️"
data.selection = FamilyActivitySelection(includeEntireCategory: true, applicationTokens: [4], webDomainTokens: [7])
data.groups = []
data.beginMode("Play")
data.selection = FamilyActivitySelection(includeEntireCategory: true, categoryTokens: [6])
data.groups = [CategoryGroup(id: 6)]
data = try JSONDecoder().decode(BlockData.self, from: JSONEncoder().encode(data))
precondition(data.modeNames == ["Home","Play","Work"] && data.mode == "Play")
data.started = Date()
precondition(!data.activate("Home") && !data.activate("Work", discardingCurrent: true))
data.started = nil
precondition(data.activate("Home") && data.selection.categoryTokens == [2] && data.groups?.first?.id == 2)
data.selection.applicationTokens = [42]
precondition(data.activate("Work") && data.selection.applicationTokens == [4] && data.selection.webDomainTokens == [7])
precondition(data.symbol(for: "Work") == "☕️" && data.symbol(for: "Home") == "🏡")
precondition(data.groups?.isEmpty == true && !data.permits("play", renaming: true))
precondition(data.activate("Play") && data.groups?.first?.id == 6)
precondition(data.activate("Home", discardingCurrent: true) && !data.activate("Play"))
precondition(data.selection.applicationTokens == [42] && data.modeNames == ["Home","Work"])
precondition(data.block == legacy.block && data.spare == legacy.spare && data.history.first?.id == legacy.history.first?.id)
print("Legacy upgrade, independent mode lists, relaunch, groups, session lock, deletion and pairing passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
