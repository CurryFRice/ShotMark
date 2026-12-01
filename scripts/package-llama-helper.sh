#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Resources/Helpers"
BREW="${HOMEBREW_PREFIX:-/opt/homebrew}"
LLAMA_CELLAR="$(brew --prefix llama.cpp)"
GGML_CELLAR="$(brew --prefix ggml)"
OPENSSL_CELLAR="$(brew --prefix openssl@4)"
OMP_CELLAR="$(brew --prefix libomp)"

rm -rf "$DEST"
mkdir -p "$DEST/llama" "$DEST/lib"

cp "$LLAMA_CELLAR/bin/llama-server" "$DEST/llama/llama-server"
chmod +x "$DEST/llama/llama-server"

# Libraries required by llama-server and the ggml backends.
for source in \
    "$LLAMA_CELLAR/lib/libllama.1.0.0.dylib" \
    "$LLAMA_CELLAR/lib/libllama-common.1.0.0.dylib" \
    "$LLAMA_CELLAR/lib/libmtmd.1.0.0.dylib" \
    "$LLAMA_CELLAR/lib/libllama-server-impl.dylib" \
    "$GGML_CELLAR/lib/libggml.1.0.0.dylib" \
    "$GGML_CELLAR/lib/libggml-base.1.0.0.dylib" \
    "$OPENSSL_CELLAR/lib/libssl.4.dylib" \
    "$OPENSSL_CELLAR/lib/libcrypto.4.dylib" \
    "$OMP_CELLAR/lib/libomp.dylib"; do
    test -e "$source" || { echo "Missing $source"; exit 1; }
    cp -L "$source" "$DEST/lib/"
done

# Compatibility names used by the upstream Mach-O load commands.
ln -sf libllama.1.0.0.dylib "$DEST/lib/libllama.1.dylib"
ln -sf libllama-common.1.0.0.dylib "$DEST/lib/libllama-common.1.dylib"
ln -sf libmtmd.1.0.0.dylib "$DEST/lib/libmtmd.1.dylib"
ln -sf libggml.1.0.0.dylib "$DEST/lib/libggml.1.dylib"
ln -sf libggml-base.1.0.0.dylib "$DEST/lib/libggml-base.1.dylib"

# ggml discovers dynamic backends next to the executable.
cp -L "$GGML_CELLAR/libexec/libggml-metal.so" "$DEST/llama/"
cp -L "$GGML_CELLAR/libexec/libggml-blas.so" "$DEST/llama/"
cp -L "$GGML_CELLAR/libexec/libggml-cpu-apple_m1.so" "$DEST/llama/"
chmod +x "$DEST/llama/"*.so

rewrite_macho() {
    local file="$1"
    local prefix="$2"
    [[ -f "$file" ]] || return 0
    local old
    while IFS= read -r old; do
        [[ "$old" == /* ]] || continue
        local base="${old:t}"
        install_name_tool -change "$old" "${prefix}${base}" "$file" 2>/dev/null || true
    done < <(otool -L "$file" | tail -n +2 | awk '{print $1}' | grep '^/opt/homebrew/' || true)

    while IFS= read -r old; do
        [[ "$old" == @rpath/* ]] || continue
        local base="${old#@rpath/}"
        install_name_tool -change "$old" "${prefix}${base}" "$file" 2>/dev/null || true
    done < <(otool -L "$file" | tail -n +2 | awk '{print $1}' | grep '^@rpath/' || true)
}

rewrite_macho "$DEST/llama/llama-server" '@loader_path/../lib/'
for backend in "$DEST/llama/"*.so; do
    rewrite_macho "$backend" '@loader_path/../lib/'
    codesign --force --sign - "$backend" >/dev/null 2>&1 || true
done
for library in "$DEST/lib/"*.dylib; do
    rewrite_macho "$library" '@loader_path/'
    install_name_tool -id "@rpath/${library:t}" "$library" >/dev/null 2>&1 || true
    codesign --force --sign - "$library" >/dev/null 2>&1 || true
done
codesign --force --sign - "$DEST/llama/llama-server" >/dev/null 2>&1 || true

# Include third-party license texts with the shipped helper.
mkdir -p "$DEST/licenses"
cp "$LLAMA_CELLAR/LICENSE" "$DEST/licenses/llama.cpp-MIT.txt"
cp "$GGML_CELLAR/LICENSE" "$DEST/licenses/ggml-MIT.txt"
if [[ -f "$OMP_CELLAR/LICENSE" ]]; then
    cp "$OMP_CELLAR/LICENSE" "$DEST/licenses/libomp-MIT.txt"
elif [[ -f "$OMP_CELLAR/LICENSE.txt" ]]; then
    cp "$OMP_CELLAR/LICENSE.txt" "$DEST/licenses/libomp-MIT.txt"
fi
if [[ -f "$OPENSSL_CELLAR/LICENSE" ]]; then
    cp "$OPENSSL_CELLAR/LICENSE" "$DEST/licenses/openssl-Apache-2.0.txt"
elif [[ -f "$OPENSSL_CELLAR/LICENSE.txt" ]]; then
    cp "$OPENSSL_CELLAR/LICENSE.txt" "$DEST/licenses/openssl-Apache-2.0.txt"
fi

cat > "$DEST/THIRD_PARTY.md" <<'EOF'
# Third-party components

ShotMark bundles a llama.cpp runtime for optional local translation.

- llama.cpp — MIT
- ggml — MIT
- libomp — MIT
- OpenSSL — Apache License 2.0
- Hy-MT3-1.8B-Q4_K_M — Apache License 2.0, Tencent Hunyuan

The corresponding license texts are stored in `licenses/`.
EOF

echo "Packaged llama.cpp helper at $DEST"
du -sh "$DEST"
