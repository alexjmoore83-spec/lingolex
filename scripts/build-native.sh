#!/usr/bin/env bash
# Builds the Lingolex macOS app (and a command-line self-test) from source.
#
# Requirements: macOS 14+, Xcode command line tools (swiftc, clang), the prebuilt static library
# native/build/rust/release/libtinyasr.a, and the compressed model packs.
#
# Model sources (first match wins):
#   1. $LINGOLEX_MODELS_DIR (directory containing *.tzf.gz)
#   2. ~/tinyasr-ref/models
#   3. native/Resources/Models
# Missing packs are downloaded from Hugging Face (TelegramMessenger/TinyASR).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NATIVE="$ROOT/native"
BUILD="$NATIVE/build"
STAGE="$BUILD/Resources"
APP="$BUILD/Lingolex.app"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

PACKS=(en-ru-uk en-es-it-pt fr-de tr-az zh ar fa)
HF_BASE="https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models"

find_models_dir() {
  for d in "${LINGOLEX_MODELS_DIR:-}" "$HOME/tinyasr-ref/models" "$NATIVE/Resources/Models"; do
    if [ -n "$d" ] && [ -f "$d/en-ru-uk.tzf.gz" ]; then echo "$d"; return 0; fi
  done
  return 1
}

echo "▸ Staging resources"
mkdir -p "$STAGE/Base" "$STAGE/Models" "$STAGE/Fonts" "$BUILD/bin"
cp "$NATIVE/Resources/models.json" "$STAGE/models.json"
cp "$NATIVE/Resources/BrandIcon.png" "$STAGE/BrandIcon.png"
cp "$NATIVE/Resources/AppIcon.icns" "$STAGE/AppIcon.icns"
cp "$NATIVE/Resources/Fonts/"*.ttf "$STAGE/Fonts/"
cp "$ROOT/web/assets/models/silero_vad.onnx.gz" "$ROOT/web/assets/models/tinylid.bin.gz" "$ROOT/web/assets/models/tinypar.tpar.gz" "$STAGE/Base/"

MODELS_DIR="$(find_models_dir || true)"
for p in "${PACKS[@]}"; do
  dst="$STAGE/Models/$p.tzf.gz"
  if [ -f "$dst" ] && [ -z "${LINGOLEX_REFRESH_MODELS:-}" ]; then continue; fi
  if [ -n "$MODELS_DIR" ] && [ -f "$MODELS_DIR/$p.tzf.gz" ]; then
    cp "$MODELS_DIR/$p.tzf.gz" "$dst"
  else
    echo "  downloading $p.tzf.gz from Hugging Face…"
    curl -fsSL --retry 3 -o "$dst" "$HF_BASE/$p.tzf.gz"
  fi
done

if [ ! -f "$NATIVE/build/rust/release/libtinyasr.a" ]; then
  echo "✗ Missing native/build/rust/release/libtinyasr.a — build tinyasr first (see README)." >&2
  exit 1
fi

echo "▸ Compiling C bridge"
xcrun --sdk macosx clang -O2 -target arm64-apple-macos14.0 -c "$NATIVE/Sources/bridge.c" -I"$NATIVE/Sources" -I"$ROOT/third_party/tinyasr/include" -o "$BUILD/bridge.o"

COMMON_FLAGS=(-O -swift-version 5 -target arm64-apple-macos14.0 -import-objc-header "$NATIVE/Sources/Bridge.h" -I"$ROOT/third_party/tinyasr/include")
LINK_LIBS=("$BUILD/bridge.o" "$NATIVE/build/rust/release/libtinyasr.a" -lz -framework AVFoundation -framework AppKit -framework SwiftUI -framework UniformTypeIdentifiers -framework CoreText)

echo "▸ Building lingolex-cli"
xcrun swiftc "${COMMON_FLAGS[@]}" \
  "$NATIVE/Sources/Models.swift" "$NATIVE/Sources/AudioIO.swift" "$NATIVE/Sources/Engine.swift" "$NATIVE/Sources/CLI/main.swift" \
  -o "$BUILD/bin/lingolex-cli" "${LINK_LIBS[@]}"

if [ "${1:-all}" = "cli" ]; then echo "✓ CLI at $BUILD/bin/lingolex-cli"; exit 0; fi

echo "▸ Building Lingolex.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R "$STAGE/." "$APP/Contents/Resources/"

SWIFT_SOURCES=()
for f in "$NATIVE"/Sources/*.swift; do SWIFT_SOURCES+=("$f"); done

xcrun swiftc "${COMMON_FLAGS[@]}" "${SWIFT_SOURCES[@]}" -o "$APP/Contents/MacOS/Lingolex" "${LINK_LIBS[@]}"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.lingolex.mac</string>
  <key>CFBundleName</key><string>Lingolex</string>
  <key>CFBundleDisplayName</key><string>Lingolex</string>
  <key>CFBundleExecutable</key><string>Lingolex</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSMicrophoneUsageDescription</key><string>Lingolex uses your microphone to turn speech into text — everything is transcribed on this Mac.</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0-or-later · powered by tinyasr</string>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▸ Signing (ad-hoc)"
codesign --force --deep --sign - "$APP" >/dev/null

echo "✓ Built $APP"
du -sh "$APP"
