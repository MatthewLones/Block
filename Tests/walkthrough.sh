#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
    echo 'enum ScenePhase { case active, inactive, background }'
    echo 'enum Model {'
    sed -n '/^    enum Step: Int/p' Puck/Model.swift
    echo '}'
    sed -n '/^struct SetupWalkthrough {/,/^}/p' Puck/PuckApp.swift
    cat <<'SWIFT'
var replay = SetupWalkthrough()
replay.scene(.active, configured: false, busy: false)
precondition(replay.step == nil)
replay.scene(.background, configured: true, busy: false)
replay.scene(.inactive, configured: true, busy: false)
replay.scene(.active, configured: true, busy: false)
precondition(replay.step == .welcome)
replay.advance()
replay.scene(.inactive, configured: true, busy: false)
replay.scene(.active, configured: true, busy: false)
precondition(replay.step == .permission)
replay.advance()
precondition(replay.step == .apps)
replay.advance()
precondition(replay.step == .contacts)
replay.advance()
precondition(replay.step == .pair)
replay.advance()
precondition(replay.step == nil)
replay.scene(.background, configured: true, busy: true)
replay.scene(.active, configured: true, busy: true)
precondition(replay.step == nil)
replay.scene(.active, configured: true, busy: false)
precondition(replay.step == nil)
replay = SetupWalkthrough()
replay.scene(.active, configured: true, busy: false)
precondition(replay.step == .welcome)
replay.step = nil
replay.scene(.inactive, configured: true, busy: false)
replay.scene(.active, configured: true, busy: false)
precondition(replay.step == nil)
print("First setup, cold launch, foreground replay, prompts, completion, skip and active-session bypass passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
