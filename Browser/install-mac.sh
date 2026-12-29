#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077
support="$HOME/Library/Application Support"
target="$support/BlockTabs"
hosts="$support/Mozilla/NativeMessagingHosts"
name=app.blockfocus.tabs
mkdir -p "$target" "$hosts"
if [ -e "$hosts/$name.json" ] && [ "$(plutil -extract path raw "$hosts/$name.json")" != "$target/BlockTabs" ]; then
    echo "Another native host is installed with this name." >&2
    exit 1
fi
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" -j 1 -O TabBridge.swift -o "$target/BlockTabs.new"
codesign --force --sign "${BLOCK_SIGN_ID:--}" --identifier "$name" --options runtime "$target/BlockTabs.new"
codesign --verify --strict "$target/BlockTabs.new"
mv "$target/BlockTabs.new" "$target/BlockTabs"
cp native.json "$hosts/$name.new"
plutil -replace path -string "$target/BlockTabs" "$hosts/$name.new"
plutil -convert json "$hosts/$name.new"
mv "$hosts/$name.new" "$hosts/$name.json"
echo "Installed the on-demand Block tabs helper for this user."
