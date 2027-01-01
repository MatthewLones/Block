#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
# A listing must match the native host origin. Never ship a test ID by
# accident when one store has approved a package ahead of the other.
FirefoxListing="${FirefoxListing:-https://addons.mozilla.org/firefox/addon/puck-pause-tabs/}"
for kind in Chrome Edge; do
  idKey="${kind}ExtensionID"
  listingKey="${kind}Listing"
  extensionID=${(P)idKey:-}
  listing=${(P)listingKey:-}
  if [[ -n "$listing" || -n "$extensionID" ]]; then
    if [[ "$kind" == Chrome ]]; then
      prefix='https://chromewebstore.google.com/detail/'
    else
      prefix='https://microsoftedge.microsoft.com/addons/detail/'
    fi
    [[ "$extensionID" =~ '^[a-p]{32}$' && "$listing" == "$prefix"* && "${listing%/}" == *"/$extensionID" ]] || {
      echo "$kind requires a matching approved store URL and 32-character ID." >&2; exit 1
    }
  fi
done
[[ -z "${FirefoxListing:-}" || "$FirefoxListing" == https://addons.mozilla.org/*/firefox/addon/* || "$FirefoxListing" == https://addons.mozilla.org/firefox/addon/* ]] || {
  echo 'Expected a Mozilla Add-ons listing.' >&2; exit 1
}
dest=${1:-"$PWD/build/Puck for Mac.app"}
out="$dest/Contents"
mkdir -p "$out/MacOS" "$out/Resources"
rm -f "$out/MacOS/BlockSiteFilter" "$out/Library/LaunchDaemons/app.blockfocus.companion.SiteFilter.plist"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Icon.iconset"
for n in 16 32 128 256 512; do
 for scale in 1 2; do
    suffix=""
    if (( scale == 2 )); then suffix="@2x"; fi
    sips -z $((n*scale)) $((n*scale)) Shield/PuckLogo.png --out "$tmp/Icon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns "$tmp/Icon.iconset" -o "$out/Resources/Icon.icns"
cp -R Mac/SiteIcons "$out/Resources/"
cp Mac/Info.plist "$out/Info.plist"
plutil -replace FriendsService -string "$(plutil -extract FriendsService raw Config/Info.plist)" "$out/Info.plist"
sh Browser/package.sh "$out/Resources/Extensions"
for var in FirefoxListing ChromeListing EdgeListing ChromeExtensionID EdgeExtensionID; do
  val=${(P)var:-}
  if [[ -n "$val" ]]; then plutil -insert "$var" -string "$val" "$out/Info.plist"; fi
done
xcrun clang -mmacosx-version-min=14.0 -O2 -Wall -Werror Browser/TabBridge.c -o "$out/MacOS/BlockTabs"
codesign --force --identifier app.blockfocus.tabs --sign "${BLOCK_SIGN_ID:--}" --options runtime "$out/MacOS/BlockTabs"
appflags=()
if [[ "${BLOCK_SAFARI:-0}" == 1 ]]; then
  zsh Browser/Safari/build.sh "$out" "$tmp"
  appflags=(--entitlements "$tmp/app.entitlements")
elif [[ -d "$out/PlugIns/PauseTabs.appex" ]]; then
  echo "Use a separate output directory for non-Safari builds." >&2
  exit 1
fi
args=(-swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" -j 1 -O Mac/Rules.swift)
xcrun swiftc "${args[@]}" Mac/BrowserSetup.swift Mac/TabRelay.swift Mac/SafariLink.swift Browser/Safari/State.swift Mac/PuckMac.swift Puck/LiveSession.swift Puck/CompanionTransport.swift Puck/NearbySession.swift -o "$out/MacOS/PuckMac"
codesign --force --sign "${BLOCK_SIGN_ID:--}" --options runtime "${appflags[@]}" "$dest"
codesign --verify --strict --deep "$dest"
