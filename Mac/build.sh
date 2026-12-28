#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
dest=${1:-"$PWD/build/Block for Mac.app"}
out="$dest/Contents"
mkdir -p "$out/MacOS" "$out/Resources"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Icon.iconset"
for n in 16 32 128 256 512; do
 for scale in 1 2; do
    suffix=""
    if (( scale == 2 )); then suffix="@2x"; fi
    sips -z $((n*scale)) $((n*scale)) Shield/BlockLogo.png --out "$tmp/Icon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns "$tmp/Icon.iconset" -o "$out/Resources/Icon.icns"
cp Mac/Info.plist "$out/Info.plist"
plutil -replace FriendsService -string "$(plutil -extract FriendsService raw Config/Info.plist)" "$out/Info.plist"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" -j 1 Mac/Rules.swift Mac/BlockMac.swift Block/CompanionTransport.swift -o "$out/MacOS/BlockMac"
codesign --force --sign "${BLOCK_SIGN_ID:--}" --options runtime "$dest"
codesign --verify --strict "$dest"
