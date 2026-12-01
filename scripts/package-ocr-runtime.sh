#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Resources/OCR"
RUNTIME="$DEST/Runtime"
BREW="${HOMEBREW_PREFIX:-/opt/homebrew}"
ONNX_PREFIX="$(brew --prefix onnxruntime)"

rm -rf "$RUNTIME"
mkdir -p "$RUNTIME" "$DEST"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cp -L "$ONNX_PREFIX/lib/libonnxruntime.1.32.0.dylib" "$TMP/"

if ! command -v dylibbundler >/dev/null 2>&1; then
    echo "dylibbundler is required: brew install dylibbundler" >&2
    exit 1
fi

dylibbundler -od -b -x "$TMP/libonnxruntime.1.32.0.dylib" \
    -d "$RUNTIME" -p '@loader_path' >/tmp/shotmark-ocr-dylibbundler.log 2>&1 || {
        tail -30 /tmp/shotmark-ocr-dylibbundler.log
        exit 1
    }

cp "$TMP/libonnxruntime.1.32.0.dylib" "$RUNTIME/"
ln -sf libonnxruntime.1.32.0.dylib "$RUNTIME/libonnxruntime.1.dylib"
ln -sf libonnxruntime.1.32.0.dylib "$RUNTIME/libonnxruntime.dylib"

if [[ ! -f "$DEST/PP-OCRv6_rec_small.onnx" ]]; then
    curl -L --fail --retry 3 \
        -o "$DEST/PP-OCRv6_rec_small.onnx" \
        'https://modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6/rec/PP-OCRv6_rec_small.onnx'
fi

if [[ ! -f "$DEST/ppocrv6_dict.txt" ]]; then
    curl -L --fail --retry 3 \
        -o "$DEST/ppocrv6_dict.txt" \
        'https://modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/paddle/PP-OCRv6/rec/PP-OCRv6_rec_small/ppocrv6_dict.txt'
fi

EXPECTED_MODEL_SHA="6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884"
ACTUAL_MODEL_SHA="$(shasum -a 256 "$DEST/PP-OCRv6_rec_small.onnx" | awk '{print $1}')"
if [[ "$ACTUAL_MODEL_SHA" != "$EXPECTED_MODEL_SHA" ]]; then
    echo "PP-OCRv6 model checksum mismatch" >&2
    exit 1
fi

mkdir -p "$DEST/licenses"
cp "$ONNX_PREFIX/LICENSE" "$DEST/licenses/onnxruntime-MIT.txt"
for formula in onnx protobuf re2 abseil; do
    prefix="$(brew --prefix "$formula")"
    if [[ -f "$prefix/LICENSE" ]]; then
        cp "$prefix/LICENSE" "$DEST/licenses/${formula}-license.txt"
    fi
    if [[ -f "$prefix/NOTICE" ]]; then
        cp "$prefix/NOTICE" "$DEST/licenses/${formula}-NOTICE.txt"
    fi
done

echo "Packaged PP-OCRv6 runtime at $DEST"
du -sh "$DEST"
