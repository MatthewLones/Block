#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -f "$dir/main.swift"; rmdir "$dir"' EXIT
cat Mac/Rules.swift >"$dir/main.swift"
cat >>"$dir/main.swift" <<'SWIFT'
let old = try JSONDecoder().decode(Rules.self, from:Data(#"{"apps":[],"domains":["youtube.com"]}"#.utf8))
precondition(old.strictBrowsers == nil)
var guardState = BrowserGuard()
let base = Date()
func tick(_ time:Double, _ online:Set<String>, _ start:Int? = 1) {
    guardState.update(session:start,watched:["zen","chrome"],connected:online,now:base.addingTimeInterval(time))
}
tick(0,["chrome","zen"])
precondition(guardState.next == nil)
tick(1,["chrome"])
tick(3,[])
precondition(guardState.hidden.isEmpty)
tick(4,[])
precondition(guardState.hidden == ["zen"])
tick(5,["chrome"])
precondition(guardState.next == nil)
precondition(guardState.repair("zen",now:base.addingTimeInterval(6)))
tick(25,[])
precondition(guardState.hidden.isEmpty)
tick(26,["chrome"])
precondition(guardState.hidden == ["zen"])
precondition(!guardState.repair("zen",now:base.addingTimeInterval(26)))
tick(27,["zen","chrome"])
precondition(guardState.hidden.isEmpty && guardState.next == nil)
tick(29,[])
tick(32,[])
precondition(guardState.hidden == ["zen","chrome"])
tick(33,[],nil)
precondition(guardState.hidden.isEmpty && guardState.used.isEmpty && guardState.next == nil)
tick(34,[],2)
tick(37,[],2)
precondition(guardState.repair("zen",now:base.addingTimeInterval(38)))
tick(39,["zen"],2)
precondition(guardState.repairs.isEmpty && guardState.hidden == ["chrome"])
var relaunched = BrowserGuard()
relaunched.update(session:2,watched:["zen"],connected:[],now:base,previouslyUsed:["zen"])
relaunched.update(session:2,watched:["zen"],connected:[],now:base.addingTimeInterval(4))
precondition(!relaunched.repair("zen",now:base.addingTimeInterval(4)))
print("Strict mode transitions passed")
SWIFT
swift "$dir/main.swift"
