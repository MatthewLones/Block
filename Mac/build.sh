#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
dest=${1:-"$PWD/build/Block for Mac.app"}
out="$dest/Contents"
mkdir -p "$out/MacOS" "$out/Resources" "$out/Library/LaunchDaemons"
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
sh Browser/package.sh "$out/Resources/Extensions"
for var in FirefoxListing ChromeListing EdgeListing ChromeExtensionID EdgeExtensionID; do
  val=${(P)var:-}
  if [[ -n "$val" ]]; then plutil -insert "$var" -string "$val" "$out/Info.plist"; fi
done
xcrun clang -mmacosx-version-min=14.0 -O2 -Wall -Werror Browser/TabBridge.c -o "$out/MacOS/BlockTabs"
codesign --force --identifier app.blockfocus.tabs --sign "${BLOCK_SIGN_ID:--}" --options runtime "$out/MacOS/BlockTabs"
label=app.blockfocus.companion.SiteFilter
cp "Mac/$label.plist" "$out/Library/LaunchDaemons/"
args=(-swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" -j 1 -O Mac/Rules.swift Mac/FilterAPI.swift)
xcrun swiftc "${args[@]}" Mac/LocalDNS.swift Mac/SiteFilter.swift -o "$out/MacOS/BlockSiteFilter"
codesign --force --identifier "$label" --sign "${BLOCK_SIGN_ID:--}" --options runtime "$out/MacOS/BlockSiteFilter"
xcrun swiftc "${args[@]}" Mac/FilterClient.swift Mac/BrowserSetup.swift Mac/TabRelay.swift Mac/BlockMac.swift Mac/LiveSession.swift Block/CompanionTransport.swift Block/NearbySession.swift -o "$out/MacOS/BlockMac"
codesign --force --sign "${BLOCK_SIGN_ID:--}" --options runtime "$dest"
codesign --verify --strict --deep "$dest"
