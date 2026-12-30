#!/usr/bin/env bash
set -euo pipefail

PKG2ZIP_REPO="https://github.com/lusid1/pkg2zip.git"
PKG2ZIP_REF="2.6"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_PATH="${1:-$ROOT_DIR/Sources/NPSBrowser/Resources/pkg2zip}"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "Cloning lusid1/pkg2zip ($PKG2ZIP_REF)..."
git clone --depth 1 --branch "$PKG2ZIP_REF" "$PKG2ZIP_REPO" "$WORK_DIR/src"

cd "$WORK_DIR/src"

CC="/usr/bin/clang"
CFLAGS="-arch arm64 -std=c99 -pipe -fvisibility=hidden -Wall -Wextra -DNDEBUG -D_GNU_SOURCE -O2 -mmacosx-version-min=14.0"

SRC=(
  miniz_tdef.c
  puff.c
  pkg2zip.c
  pkg2zip_aes.c
  pkg2zip_crc32.c
  pkg2zip_out.c
  pkg2zip_psp.c
  pkg2zip_sys.c
  pkg2zip_zip.c
  pkg2zip_zrif.c
)

echo "Building native arm64 pkg2zip..."
mkdir -p "$WORK_DIR/obj"
OBJS=()
for f in "${SRC[@]}"; do
  obj="$WORK_DIR/obj/${f%.c}.o"
  "$CC" $CFLAGS -c -o "$obj" "$f"
  OBJS+=("$obj")
done

mkdir -p "$(dirname "$OUT_PATH")"
"$CC" -arch arm64 -mmacosx-version-min=14.0 -o "$OUT_PATH" "${OBJS[@]}"
strip -x "$OUT_PATH"
chmod +x "$OUT_PATH"

file "$OUT_PATH"
otool -L "$OUT_PATH"
