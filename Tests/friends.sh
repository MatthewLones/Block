#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  echo 'import Foundation'
  sed -n '/^struct Session:/,/^}/p' Block/Model.swift
  cat Block/Days.swift
  sed -n '/^struct Streak:/,/^}/p' Block/Friends.swift
  sed -n '/^struct Crop:/,/^}/p' Block/Crop.swift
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
let partial = FamilyActivitySelection(applicationTokens:[1,2],webDomainTokens:[],categoryTokens:[])
let whole = FamilyActivitySelection(applicationTokens:[1,2],webDomainTokens:[4],categoryTokens:[5])
var tracker = PickerChanges()
let interim = tracker.apply([],from:old,to:partial,at:0)
let grouped = tracker.apply(interim,from:partial,to:whole,at:0.02)
precondition(grouped.count == 1 && grouped[0].apps == [1,2] && grouped[0].sites == [4])
let completed = tracker.apply(grouped,from:whole,to:selection,at:0.1)
precondition(completed.count == 2 && completed.last?.apps == [3])
let recovered = CategoryGroup.resolved([],selection:selection,known:completed)
precondition(recovered.count == 2 && Set(recovered.flatMap(\.apps)) == [1,2,3])
let separate = tracker.apply([],from:old,to:partial,at:2)
let later = tracker.apply(separate,from:partial,to:whole,at:3)
precondition(later.first?.apps.isEmpty == true)
print("Group reassignment, separate picker events, multi-category and cross-mode matching passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
