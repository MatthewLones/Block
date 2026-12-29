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
print("Host boundaries and aliases, preview and focus window geometry, and non-activating panels passed.")
SWIFT
} | xcrun swift -swift-version 5 -
