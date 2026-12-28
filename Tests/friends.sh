#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  cat Block/FriendCard.swift
  cat <<'SWIFT'
final class Inbox {
    var pending: FriendCard?
    var error: String?
    let id = UUID()
    var cards = [FriendCard]()
SWIFT
  sed -n '/^    func receive(/,/^    }/p' Block/Profile.swift
  cat <<'SWIFT'
}
var inbox = Inbox()
let other = UUID()
let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
let card = FriendCard(id: other, name: "A & B 🌟", days: 20, date: now)
precondition(FriendCard.read(card.link!) == card)
precondition(inbox.receive(card.link!) && inbox.pending == card && inbox.cards.isEmpty)
inbox.cards = [card]
let older = FriendCard(id: other, name: "Older", days: 1, date: now - 20)
precondition(inbox.receive(older.link!) && inbox.pending == nil)
let newer = FriendCard(id: other, name: "New", days: 21, date: now + 10)
precondition(inbox.receive(newer.link!) && inbox.pending == newer && inbox.cards == [card])
let own = FriendCard(id: inbox.id, name: "Me", days: 20, date: now)
precondition(inbox.receive(own.link!) && inbox.pending == nil)
for value in ["", "Bad\nName", "a\u{202E}", String(repeating: "a", count: 25)] {
    precondition(FriendCard.read(FriendCard(id: other, name: value, days: 2, date: now).link!) == nil)
}
precondition(FriendCard.read(FriendCard(id: other, name: "A", days: -1, date: now).link!) == nil)
precondition(FriendCard.read(URL(string: "blockfocus://streak/bad")!) == nil)
precondition(!inbox.receive(URL(string:"https://example.org")!))
print("Friend link round trips, confirmation, stale, self, invalid and updated cards passed.")
SWIFT
  echo 'typealias ApplicationToken = Int; typealias ActivityCategoryToken = Int; typealias WebDomainToken = Int'
  cat <<'SWIFT'
struct FamilyActivitySelection {
    var applicationTokens: Set<Int> = [1,2,3]
    var webDomainTokens: Set<Int> = [4]
    var categoryTokens: Set<Int> = [5,6]
}
SWIFT
  sed '/^import /d' Block/Groups.swift
  cat <<'SWIFT'
let selection = FamilyActivitySelection()
let first = CategoryGroup(category:5, apps:[1,2], sites:[4], emoji:"🎮")
let second = CategoryGroup(category:6, apps:[2,3,7], sites:[4], emoji:"💬")
let moved = CategoryGroup.assign(second, in:[first], selection:selection)
precondition(moved.count == 2 && moved[0].apps == [1] && moved[0].sites.isEmpty)
precondition(moved[1].apps == [2,3] && moved[1].sites == [4] && moved[1].emoji == "💬")
let old = FamilyActivitySelection(applicationTokens:[], webDomainTokens:[], categoryTokens:[])
precondition(CategoryGroup.updated([],from:old,to:selection).isEmpty)
print("Group reassignment, filtering and ambiguous picker updates passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
