#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/main.swift"; rmdir "$tmp"' EXIT
{
  cat Mac/Rules.swift Puck/CompanionTransport.swift
  sed -n '/^struct RecoveryContact:/,/^}/p' Puck/Model.swift
  echo 'import CryptoKit'
  echo 'import CoreImage.CIFilterBuiltins'
  sed -n '/^enum PaperKey {/,/No temporary/{ /No temporary/!p; }' Puck/Paper.swift
  echo '}'
  cat <<'SWIFT'
let ticket = String(repeating:"a9", count:16)
precondition(DesktopInvite.code(DesktopInvite.prefix + ticket) == ticket)
precondition(DesktopInvite.code(DesktopInvite.prefix + ticket + "-") == nil)
precondition(DesktopInvite.code(PaperKey.fresh()) == nil)
let first = PaperKey.fresh()
let second = PaperKey.fresh()
let saved = PaperKey.verifier(first)
precondition(first != second && first.hasPrefix("BLOCK-PAPER-1:"))
precondition(saved.count == 32 && saved == PaperKey.verifier(first))
precondition(saved != PaperKey.verifier(second) && saved != PaperKey.verifier(""))
let qr = CIFilter.qrCodeGenerator()
qr.message = Data(first.utf8)
qr.correctionLevel = "Q"
let square = qr.outputImage!.transformed(by: CGAffineTransform(scaleX:14,y:14))
let image = square.composited(over: CIImage(color:.white).cropped(to:square.extent.insetBy(dx:-80,dy:-80)))
let detector = CIDetector(ofType:CIDetectorTypeQRCode,context:CIContext(),options:nil)!
let scan = (detector.features(in:image).first as? CIQRCodeFeature)?.messageString
precondition(scan == first)
let catalog = ["a", "b", "c", "d"]
precondition(Rules.ordered(catalog,chosen:["b","d"],only:false,recent:"d",id:{ $0 }) == ["d","b","a","c"])
precondition(Rules.ordered(catalog,chosen:["b","d"],only:true,recent:nil,id:{ $0 }) == ["b","d"])
precondition(Rules.ordered(catalog,chosen:[],only:false,recent:"b",id:{ $0 }) == catalog)
var rules = Rules()
precondition(!rules.matches(nil))
precondition(Rules.host("  HTTPS://WWW.Reddit.COM.:443/u/foo?q=x  ") == "reddit.com")
precondition(Rules.host("https://host@example.com") == nil && Rules.host("file:///local") == nil)
rules.domains = ["reddit.com"]
precondition(rules.matches("reddit.com") && rules.matches("https://www.old.reddit.com/comments"))
precondition(!rules.matches("reddit.com.example.org") && !rules.matches("notreddit.com"))
precondition(!rules.matches(nil) && !rules.matches("about:blank"))
for bad in ["localhost","com","test..org","-bad.org","bad..","","127.0.0.1","foo.local","*.com","foo bar.org","foo.com\nx.com"] {
    precondition(!Rules.valid(bad))
}
rules.domains = Set(Rules.suggestions)
for host in ["m.youtube.com","instagram.com","www.x.com","twitter.com","youtu.be","studio.youtube.com"] {
    precondition(rules.matches(host))
}
precondition(!rules.matches("youtube.com.example.org") && !rules.matches("example.org"))
let normal = RecoveryContact(name:"Test",number:"+1 (613) 555-0100")!
let same = RecoveryContact(name:"Other",number:"1.613.555.0100")!
precondition(!RecoveryContact.validList([]))
precondition(RecoveryContact.validList([normal]))
precondition(!RecoveryContact.validList([normal,same]))
let people = (0...10).map { RecoveryContact(name:"Test",number:"61355501"+String(10+$0))! }
precondition(RecoveryContact.validList(Array(people.prefix(10))))
precondition(!RecoveryContact.validList(people))
precondition(normal.id == same.id && normal.phone == "+16135550100")
precondition(RecoveryContact(name:"Invalid",number:"613-555-0100;123") == nil)
precondition(RecoveryContact(name:"Invalid",number:"6135550100,6135550199") == nil)
precondition(RecoveryContact(name:"Invalid",number:"9FB5EFADE2") == nil)
print("QR, contact normalization, domain boundaries and shortcuts passed.")
let request = CompanionState(started:1000,version:6)
let instant = Date(timeIntervalSince1970:1000.51)
precondition(request.releases(start:instant,first:5,latest:8))
precondition(!request.releases(start:instant,first:7,latest:8))
precondition(!request.releases(start:instant,first:3,latest:5))
precondition(!request.releases(start:instant+1,first:3,latest:8))
precondition(!request.releases(start:nil,first:nil,latest:8))
precondition(CompanionState(started:1000,version:8,firstVersion:4).matchesRelease(request))
precondition(!CompanionState(started:1000,version:8,firstVersion:8).matchesRelease(request))
precondition(!CompanionState(version:8).matchesRelease(request))
print("Mac release, same-second restart, stale, future and ended session checks passed.")
SWIFT
} > "$tmp/main.swift"
xcrun swift "$tmp/main.swift"
