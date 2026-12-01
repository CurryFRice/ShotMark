#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILT_APP="$ROOT/build/ShotMark.app"
TARGET_APP="/Applications/ShotMark.app"

# Stop any running copy built from this project or already installed.
pkill -f "/ShotMark.app/Contents/MacOS/ShotMark" 2>/dev/null || true
pkill -f "/ShotMark.app/Contents/Helpers/llama/llama-server" 2>/dev/null || true
sleep 0.5

"$ROOT/scripts/build-app.sh" release

rm -rf "$TARGET_APP"
ditto "$BUILT_APP" "$TARGET_APP"

# Verify the installed bundle before launching it.
codesign --verify --deep --strict "$TARGET_APP"

echo "Installed: $TARGET_APP"
open "$TARGET_APP"
