#!/bin/sh
# Builds local review artifacts only. No login, signing or store submission.
set -eu
dest="${1:?Pass an output directory}"
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sh Browser/package.sh "$tmp"
for name in Mozilla Chrome Edge; do
  dir="$tmp/store-$name"
  mkdir "$dir"
  if [ "$name" = Mozilla ]; then
    cp "$tmp/Zen/"* "$dir/"
  else
    cp "$tmp/Chromium/"* "$dir/"
    plutil -remove key "$dir/manifest.json"
    plutil -convert json "$dir/manifest.json"
  fi
  cp Browser/LICENSE "$dir/LICENSE"
  (cd "$dir" && zip -q -X "$tmp/$name.zip" LICENSE manifest.json sites.js background.js pause.js icon.png panel.css panel.html panel.js)
  mv "$tmp/$name.zip" "$dest/$name.zip"
done
(cd "$dest" && shasum -a 256 Mozilla.zip Chrome.zip Edge.zip >SHA256SUMS)
