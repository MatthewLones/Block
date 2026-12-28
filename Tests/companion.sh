#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/main.swift"; rmdir "$tmp"' EXIT
{
  cat Mac/Rules.swift Mac/LocalDNS.swift Block/CompanionTransport.swift
  sed -n '/^struct RecoveryContact:/,/^}/p' Block/Model.swift
  echo 'import CryptoKit'
  echo 'import CoreImage.CIFilterBuiltins'
  sed -n '/^enum PaperKey {/,/No temporary/{ /No temporary/!p; }' Block/Paper.swift
  echo '}'
  cat <<'SWIFT'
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
precondition(normal.id == same.id && normal.phone == "+16135550100")
precondition(RecoveryContact(name:"Invalid",number:"613-555-0100;123") == nil)
precondition(RecoveryContact(name:"Invalid",number:"6135550100,6135550199") == nil)
precondition(RecoveryContact(name:"Invalid",number:"9FB5EFADE2") == nil)
print("QR, contact normalization, domain boundaries and shortcuts passed.")
let responder = LocalDNS()!
for short in [[],[1,2,3],[UInt8](repeating:255,count:25)] {
    precondition(LocalDNS.negativeReply(short) == nil)
}
for type in ["A","AAAA","HTTPS"] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath:"/usr/bin/dig")
    process.arguments = ["@127.0.0.1","-p",String(responder.port),"+time=1","+tries=1","www.youtube.com.",type]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    process.waitUntilExit()
    let response = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
    guard response.contains("status: NXDOMAIN") else { print(response); exit(1) }
}
print("Loopback DNS rejected IPv4, IPv6 and HTTPS lookups without changing system DNS.")
SWIFT
} > "$tmp/main.swift"
xcrun swift "$tmp/main.swift"
