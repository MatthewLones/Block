#!/bin/sh
set -eu
dest="${1:?provide destination}"
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
cd "$(dirname "$0")"
for family in Zen Chromium; do
  mkdir -p "$dest/$family"
  cp Zen/background.js Zen/icon.png Zen/pause.js "$family/manifest.json" "$dest/$family/"
  rm -f "$dest/$family.zip"
  (cd "$dest/$family" && zip -q -X "$dest/$family.zip" manifest.json background.js icon.png pause.js)
done
