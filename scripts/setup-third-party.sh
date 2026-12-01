#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo "Installing llama.cpp / ONNX Runtime / dylibbundler..."
brew install llama.cpp onnxruntime dylibbundler

echo "Packaging llama.cpp helper..."
"$ROOT/scripts/package-llama-helper.sh"

echo "Packaging PP-OCRv6 runtime and models..."
"$ROOT/scripts/package-ocr-runtime.sh"

echo "Third-party runtimes are ready."
