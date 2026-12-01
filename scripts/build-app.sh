#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-release}"
APP="$ROOT/build/ShotMark.app"

if [[ ! -x "$ROOT/Resources/Helpers/llama/llama-server" ]] || \
   [[ ! -f "$ROOT/Resources/OCR/PP-OCRv6_rec_small.onnx" ]] || \
   [[ ! -f "$ROOT/Resources/OCR/Runtime/libonnxruntime.1.dylib" ]]; then
    echo "Third-party OCR/translation runtimes are missing." >&2
    echo "Run ./scripts/setup-third-party.sh once, then rebuild." >&2
    exit 1
fi

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path --package-path "$ROOT")"
swift build -c "$CONFIG" --package-path "$ROOT"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ShotMark" "$APP/Contents/MacOS/ShotMark"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/Hy-MT3-LICENSE.txt" "$APP/Contents/Resources/Hy-MT3-LICENSE.txt"
mkdir -p "$APP/Contents/Helpers" "$APP/Contents/Resources/OCR"
ditto "$ROOT/Resources/Helpers" "$APP/Contents/Helpers"
ditto "$ROOT/Resources/OCR" "$APP/Contents/Resources/OCR"
chmod +x "$APP/Contents/MacOS/ShotMark" "$APP/Contents/Helpers/llama/llama-server"

codesign --force --deep --sign - "$APP" >/dev/null

echo "Built: $APP"
echo "Run:   open \"$APP\""
