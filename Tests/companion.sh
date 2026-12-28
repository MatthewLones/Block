#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/main.swift"; rmdir "$tmp"' EXIT
{
  cat Mac/Rules.swift Block/CompanionTransport.swift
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
rules.strict = true
precondition(!rules.matches(nil))
precondition(Rules.host("  HTTPS://WWW.Reddit.COM.:443/u/foo?q=x  ") == "reddit.com")
precondition(Rules.host("https://host@example.com") == nil && Rules.host("file:///local") == nil)
rules.domains = ["reddit.com"]
precondition(rules.matches("reddit.com") && rules.matches("https://www.old.reddit.com/comments"))
precondition(!rules.matches("reddit.com.example.org") && !rules.matches("notreddit.com"))
precondition(rules.matches(nil) && rules.matches("about:blank"))
rules.strict = false
precondition(!rules.matches(nil) && !rules.matches("about:blank"))
print("Paper key uniqueness, replacement, QR round trip, Mac domain boundaries and unknown address rules passed.")
SWIFT
} > "$tmp/main.swift"
xcrun swift "$tmp/main.swift"
