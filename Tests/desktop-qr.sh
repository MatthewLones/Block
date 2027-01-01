#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/main.swift"; rmdir "$tmp"' EXIT
{
  echo 'import AppKit'
  echo 'import CoreImage.CIFilterBuiltins'
  cat Puck/CompanionTransport.swift
  sed -n '/^enum DesktopQR {/,/^}/p' Mac/PuckMac.swift
  cat <<'SWIFT'
let token=String(CompanionTransport.credential().prefix(32))
let qr=DesktopQR.image(token)!
let ci=CIImage(data:qr.tiffRepresentation!)!
let detector=CIDetector(ofType:CIDetectorTypeQRCode,context:CIContext(),options:nil)!
let scanned=(detector.features(in:ci).first as? CIQRCodeFeature)?.messageString
precondition(DesktopInvite.code(scanned ?? "") == token)
precondition(DesktopQR.image("wrong") == nil)
print("Mac image generation → QR detector → iPhone parser passed.")
SWIFT
} >"$tmp/main.swift"
xcrun swift "$tmp/main.swift"
