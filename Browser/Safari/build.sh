#!/bin/zsh
# Called by Mac/build.sh after signing the native messaging host.
set -eu
out=$1
tmp=$2
team=$(codesign -dvv "$out/MacOS/BlockTabs" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ '^[A-Z0-9]{10}$' ]] || { echo 'Safari needs an Apple signing identity.' >&2; exit 1; }
group="$team.app.blockfocus.companion.tabs"
plug="$out/PlugIns/PauseTabs.appex"
ext="$plug/Contents"
mkdir -p "$ext/MacOS" "$ext/Resources"
cp Browser/Safari/Info.plist "$ext/"
for file in "$ext/Info.plist" "$out/Info.plist"; do
  plutil -insert TabGroup -string "$group" "$file"
done
plutil -insert CFBundleVersion -string "$(plutil -extract CFBundleVersion raw "$out/Info.plist")" "$ext/Info.plist"
cp Browser/Zen/{pause.js,sites.js,panel.js,panel.css,panel.html,icon.png} Browser/LICENSE Browser/Safari/background.js "$ext/Resources/"
manifest="$ext/Resources/manifest.json"
cp Browser/Zen/manifest.json "$manifest"
plutil -remove browser_specific_settings "$manifest"
plutil -replace background.persistent -bool false "$manifest"
plutil -convert json "$manifest"
for part in app ext; do
  ent="$tmp/$part.entitlements"
  plutil -create xml1 "$ent"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups array" -c "Add :com.apple.security.application-groups:0 string $group" "$ent"
done
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.app-sandbox bool true' "$tmp/ext.entitlements"
archs=($(lipo -archs "$out/MacOS/BlockTabs"))
bins=()
for arch in "${archs[@]}"; do
  bins+=("$tmp/PauseTabs.$arch")
  xcrun swiftc -swift-version 5 -target "${arch}-apple-macos14" -parse-as-library -module-name PauseTabs -application-extension -O -j 1 -Xlinker -e -Xlinker _NSExtensionMain -framework SafariServices Browser/Safari/{State,Handler}.swift -o "$tmp/PauseTabs.$arch"
done
xcrun lipo -create "${bins[@]}" -output "$ext/MacOS/PauseTabs"
codesign --force --options runtime --entitlements "$tmp/ext.entitlements" --sign "$BLOCK_SIGN_ID" "$plug"
