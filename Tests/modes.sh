#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  cat <<'SWIFT'
import Foundation
// Exercise the app's actual storage and switching logic without Screen Time permission.
typealias WebDomainToken = Int
struct FamilyActivitySelection: Codable {
    let includeEntireCategory: Bool
    var applicationTokens: Set<Int> = []
    var categoryTokens: Set<Int> = []
    var webDomainTokens: Set<Int> = []
}
struct CategoryGroup: Codable { let id: Int }
SWIFT
  sed -n '/^struct Session:/,/^enum Scan:/{ /^enum Scan:/!p; }' Puck/Model.swift
  cat <<'SWIFT'
var icons = PuckData()
icons.selection.webDomainTokens = [1, 2]
icons.websiteIcons = [1:"instagram", 2:"facebook", 3:"x"]
icons.pruneWebsiteIcons()
precondition(icons.websiteIcons == [1:"instagram", 2:"facebook"])
icons.beginMode("Study")
icons.selection.webDomainTokens = [4]
icons.pruneWebsiteIcons()
precondition(icons.websiteIcons?[1] == "instagram")
icons.otherModes = nil
icons.pruneWebsiteIcons()
precondition(icons.websiteIcons == nil && icons.selection.webDomainTokens == [4])
var legacy = PuckData()
legacy.block = Data([1,2])
legacy.spare = Data([3,4])
legacy.welcomed = true
legacy.selection.categoryTokens = [2]
legacy.groups = [CategoryGroup(id: 2)]
legacy.history = [Session(start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 200), emergency: false)]
let old = try JSONEncoder().encode(legacy)
precondition(!String(decoding: old, as: UTF8.self).contains("modeName"))
var data = try JSONDecoder().decode(PuckData.self, from: old)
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
data = try JSONDecoder().decode(PuckData.self, from: JSONEncoder().encode(data))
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
precondition(data.pucks.map(\.id) == [Data([1,2]), Data([3,4])])
precondition(!data.addPuck(Data([1,2]), named: "Duplicate"))
for n in 1...100 {
    precondition(data.addPuck(Data([UInt8(n)]), named:"Desk \(n)"))
}
data = try JSONDecoder().decode(PuckData.self, from: JSONEncoder().encode(data))
precondition(data.pucks.count == 102 && data.block == nil && data.spare == nil)
precondition(data.updatePuck(Data([2]), name:"Office") && data.pucks[3].name == "Office")
precondition(data.updatePuck(Data([2]),name:nil) && data.pucks.count == 101)
data.started = Date()
data.forgetPairings()
precondition(data.pucks.count == 101 && !data.addPuck(Data([250]), named:"") && !data.updatePuck(Data([3]),name:nil))
data.started = nil
data.paper = Data([9])
data.recoveryContacts = [RecoveryContact(name:"Alex",number:"6135550111")!]
var last = data
for puck in last.pucks { precondition(last.updatePuck(puck.id,name:nil)) }
precondition(last.hasKey && last.pucks.isEmpty)
last.paper = nil
precondition(!last.hasKey)
data.forgetPairings()
precondition(data.reviewContacts == true && data.reviewSelection == true && data.reviewPermission == true)
precondition(data.pucks.isEmpty && data.spare == nil && data.block == nil && !data.hasKey && !data.welcomed)
precondition(data.modeNames == ["Home","Work"] && data.selection.applicationTokens == [42])
precondition(data.history.first?.id == legacy.history.first?.id && data.recoveryContacts?.first?.name == "Alex")
print("100 named Pucks, migration, duplicate detection, rename, removal, active lock and selective reset passed.")
print("Legacy upgrade, independent mode lists, relaunch, groups, session lock, deletion and pairing passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
