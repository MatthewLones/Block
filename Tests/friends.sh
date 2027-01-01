#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  echo 'import Foundation'
  sed -n '/^struct Session:/,/^}/p' Puck/Model.swift
  cat Puck/Days.swift
  sed -n '/^struct Streak:/,/^}/p' Puck/Friends.swift
  sed -n '/^struct Crop:/,/^}/p' Puck/Crop.swift
  cat <<'SWIFT'
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Toronto")!
let today = calendar.startOfDay(for: Date())
let yesterday = calendar.date(byAdding:.day,value:-1,to:today)!
let book = DayBook([Session(start:yesterday,end:yesterday+60,emergency:false)],calendar:calendar)
let previous = Streak(name:"A",book:book,now:today+60,photo:nil)
let active = Streak(name:"A",book:book.including(today,now:today+60),now:today+60,photo:nil)
precondition(previous.days == 1 && active.days == 2)
precondition(previous.expires == Int(book.offset(today,by:1).timeIntervalSince1970))
precondition(active.expires == Int(book.offset(today,by:2).timeIntervalSince1970))
let totals = FocusActivity.snapshot(book.including(today, now: today+90), now: today+90)
precondition(totals.minutes.count == 91 && totals.minutes.suffix(2) == [1,2])
precondition(totals.lastWeek == 3 && totals.activeDays == 2)
let shifted = FocusActivity(endDay: totals.endDay-1, minutes: [2,3])
precondition(shifted.together(with: totals) == 1 && totals.together(with: shifted) == 1)
let snapshot = try JSONSerialization.jsonObject(with: JSONEncoder().encode(totals)) as! [String:Any]
precondition(Set(snapshot.keys) == ["endDay","minutes"])
for iso in ["2026-03-08T06:30:00Z","2026-11-01T06:30:00Z"] {
    let day = ISO8601DateFormatter().date(from:iso)!
    precondition(FocusActivity.number(book.offset(day, by: 1), calendar: calendar) == FocusActivity.number(day, calendar: calendar)+1)
}
let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(active)) as! [String:Any]
precondition(Set(keys.keys) == ["name","days","expires"])
for size in [CGSize(width:200,height:600), CGSize(width:240,height:200), CGSize(width:1024,height:1024)] {
    for zoom: CGFloat in [0.1,1,2,5,20] {
        let crop = Crop(zoom:zoom,x:100,y:-100).bounded(size)
        let scale = crop.zoom / min(size.width,size.height)
        precondition(crop.zoom >= 1 && crop.zoom <= 5)
        precondition(abs(crop.x) <= (size.width*scale-1)/2 && abs(crop.y) <= (size.height*scale-1)/2)
    }
}
print("Crop boundaries, streak expiry and minimal sync fields passed.")
SWIFT
  echo 'typealias ApplicationToken = Int; typealias ActivityCategoryToken = Int; typealias WebDomainToken = Int'
  cat <<'SWIFT'
struct PuckData {
    var selection: FamilyActivitySelection
    var groups: [CategoryGroup]?
    var otherModes: [Mode]?
    struct Mode { var selection: FamilyActivitySelection; var groups: [CategoryGroup]? }
}
struct FamilyActivitySelection {
    var applicationTokens: Set<Int> = [1,2,3]
    var webDomainTokens: Set<Int> = [4]
    var categoryTokens: Set<Int> = [5,6]
}
SWIFT
  sed '/^import /d' Puck/Groups.swift
  cat <<'SWIFT'
let selection = FamilyActivitySelection()
let first = CategoryGroup(category:5, apps:[1,2], sites:[4], emoji:"🎮")
let second = CategoryGroup(category:6, apps:[2,3,7], sites:[4], emoji:"💬")
let moved = CategoryGroup.assign(second, in:[first], selection:selection)
precondition(moved.count == 2 && moved[0].apps == [1] && moved[0].sites.isEmpty)
precondition(moved[1].apps == [2,3] && moved[1].sites == [4] && moved[1].emoji == "💬")
let old = FamilyActivitySelection(applicationTokens:[], webDomainTokens:[], categoryTokens:[])
precondition(CategoryGroup.updated([],from:old,to:selection).isEmpty)
let partial = FamilyActivitySelection(applicationTokens:[1,2],webDomainTokens:[],categoryTokens:[])
let whole = FamilyActivitySelection(applicationTokens:[1,2],webDomainTokens:[4],categoryTokens:[5])
var tracker = PickerChanges()
let interim = tracker.apply([],from:old,to:partial)
let grouped = tracker.apply(interim,from:partial,to:whole)
precondition(grouped.count == 1 && grouped[0].apps == [1,2] && grouped[0].sites == [4])
let completed = tracker.apply(grouped,from:whole,to:selection)
precondition(completed.count == 2 && completed.last?.apps == [3])
var saved = PuckData(selection:selection,otherModes:[.init(selection:whole,groups:grouped), .init(selection:partial)])
saved.refreshFolders()
precondition(saved.groups?.first?.apps == [1,2] && saved.groups?.count == 1)
precondition(saved.selection.applicationTokens == [1,2,3] && saved.selection.categoryTokens == [5,6])
precondition(saved.otherModes?.last?.groups?.first?.apps == [1,2])
precondition(saved.otherModes?.last?.selection.categoryTokens.isEmpty == true)
let originalGroups = saved.groups
saved.refreshFolders()
precondition(saved.groups == originalGroups)
let recovered = CategoryGroup.resolved([],selection:selection,known:completed)
precondition(recovered.count == 2 && Set(recovered.flatMap(\.apps)) == [1,2,3])
let separate = tracker.apply([],from:old,to:partial)
let later = tracker.apply(separate,from:partial,to:whole)
precondition(later.first?.apps == [1,2])
let categoryOnly = FamilyActivitySelection(applicationTokens:[],webDomainTokens:[],categoryTokens:[5])
var split = PickerChanges()
let emptyFolder = split.apply([],from:old,to:categoryOnly)
let updated = split.apply(emptyFolder,from:categoryOnly,to:whole)
precondition(updated.first?.apps == [1,2])
let unrelated = FamilyActivitySelection(applicationTokens:[1],webDomainTokens:[],categoryTokens:[5])
var singles = PickerChanges()
let beforeSingle = singles.apply([],from:old,to:categoryOnly)
let afterSingle = singles.apply(beforeSingle,from:categoryOnly,to:unrelated)
precondition(afterSingle.first?.apps.isEmpty == true)
let single = FamilyActivitySelection(applicationTokens:[1],webDomainTokens:[],categoryTokens:[])
var removal = PickerChanges()
let cleared = removal.apply([], from:whole, to:old)
let back = removal.apply(cleared, from:old, to:single)
precondition(back.first?.apps == [1] && back.first?.category == 5)
for intermediate in [partial, categoryOnly] {
    var retiring = PickerChanges()
    let changed = retiring.apply([], from:whole, to:intermediate)
    let erased = retiring.apply(changed, from:intermediate, to:old)
    let restored = retiring.apply(erased, from:old, to:single)
    precondition(restored.first?.apps == [1] && restored.first?.category == 5)
}
let remembered = CategoryGroup.resolved([],selection:single,known:[first])
precondition(remembered.count == 1 && remembered[0].apps == [1])
precondition(single.categoryTokens.isEmpty)
precondition(CategoryGroup.resolved([],selection:partial,known:[first,second]).first?.apps == [1])
let partialToWhole = CategoryGroup.updated(remembered,from:single,to:whole)
precondition(partialToWhole.count == 1 && partialToWhole.first?.apps == [1,2])
precondition(CategoryGroup.updated(remembered,from:single,to:old).isEmpty)
print("Group reassignment, separate picker events, multi-category and cross-mode matching passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
{
    echo 'import Foundation'
    sed -n '/^enum FriendID {/,/^}/p' Puck/Friends.swift
    sed -n '/^enum ModeSymbol {/,/^}/p' Puck/Modes.swift
    cat <<'SWIFT'
for raw in ["0000000000","0000000001","FF7710ABCD","FFFFFFFFFF","ABCDEF0000"] {
    let short = FriendID.short(raw)
    precondition(short.count == 8)
    precondition(FriendID.legacy("#" + short.lowercased()) == raw)
    precondition(FriendID.legacy(raw) == raw)
}
precondition(FriendID.handle("@Alex_23") == "alex_23")
precondition(FriendID.handle("ab") == nil && FriendID.handle("💪💪💪") == nil)
precondition(FriendID.handle("@2abc") == nil && FriendID.handle("Bob Jones") == nil)
precondition(FriendID.legacy("#00000000") == "0000000000")
precondition(FriendID.legacy("#XXXXXXXXXX") == nil)
for icon in ["🫶🏾","👩‍💻","🇨🇦","👩‍👩‍👧‍👦","1️⃣","🥌","🪿","🧋"] {
    precondition(ModeSymbol.first(in: "123 " + icon + "🐱") == icon)
}
precondition(ModeSymbol.first(in:"abc123#*") == nil)
print("Username validation, compact invite round trips and composed emoji passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
