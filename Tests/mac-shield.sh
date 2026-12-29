#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Exercise the real panel offscreen. No browser permissions or network calls.
{
  cat Mac/Rules.swift Mac/BrowserShield.swift
  cat <<'SWIFT'
_ = NSApplication.shared
var rules = Rules()
rules.domains = ["x.com","instagram.com","youtube.com"]
for address in ["https://www.youtube.com/watch?v=123","https://m.instagram.com/","https://twitter.com/","https://youtu.be/id","https://x.com/"] {
    precondition(rules.matches(address))
}
for address in ["https://notx.com","https://example.org/?url=youtube.com","https://instagram.com.example.org","about:config","https://example.org/"] {
    precondition(!rules.matches(address))
}
let browser = CGRect(x:10,y:40,width:1000,height:760)
let webArea = CGRect(x:260,y:155,width:745,height:640)
precondition(PageReader.region(window:browser,page:webArea,zen:false) == webArea)
let compact = PageReader.region(window:browser,page:browser,zen:true)!
precondition(compact.minX > browser.minX && compact.maxX < browser.maxX && compact.minY >= browser.minY+58)
precondition(PageReader.region(window:browser,page:nil,zen:false)!.minY >= browser.minY+100)
precondition(PageReader.region(window:browser,page:CGRect(x:1200,y:100,width:300,height:300),zen:true) == nil)
precondition(PageReader.isPlayer("https://www.youtube.com/watch?v=abc"))
precondition(PageReader.isPlayer("https://m.youtube.com/shorts/abc"))
for address in ["https://example.org/watch","https://youtube.com.example.org/watch","https://www.youtube.com/","https://www.youtube.com/watchlater","http://www.youtube.com/watch?v=1"] {
    precondition(!PageReader.isPlayer(address))
}
precondition(PageReader.pauseLabel("Pause (k)"))
for label in ["Play (k)","Replay","Unpause","Pause notifications","Pause watch history","Mute (m)"] {
    precondition(!PageReader.pauseLabel(label))
}
for testing in [true,false] {
    let cover = CoverWindow(preview:testing)
    precondition(!cover.isVisible && !cover.canBecomeKey && !cover.canBecomeMain)
    precondition(cover.styleMask.contains(.nonactivatingPanel))
    precondition(cover.collectionBehavior.contains(.fullScreenAuxiliary))
    let area = CGRect(x:200,y:120,width:780,height:510)
    cover.setFrame(area,display:false)
    precondition(cover.frame == area)
    cover.close()
}
print("YouTube control guards, tab-safe geometry, host boundaries and aliases, preview and focus window geometry, and non-activating panels passed.")
SWIFT
} | xcrun swift -swift-version 5 -
