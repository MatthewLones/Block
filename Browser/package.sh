#!/bin/sh
set -eu
dest="${1:?provide destination}"
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
cd "$(dirname "$0")"
for family in Zen Chromium; do
  mkdir -p "$dest/$family"
  cp Zen/sites.js Zen/panel.html Zen/panel.js Zen/panel.css Zen/background.js Zen/icon.png Zen/pause.js "$family/manifest.json" "$dest/$family/"
  rm -f "$dest/$family.zip"
  (cd "$dest/$family" && zip -q -X "$dest/$family.zip" manifest.json sites.js background.js icon.png pause.js panel.html panel.js panel.css)
done
