#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="StrongPassword"
CONFIGURATION="${CONFIGURATION:-release}"

BUILD_ARGS=(-c "$CONFIGURATION" --package-path "$ROOT_DIR")
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi
swift build "${BUILD_ARGS[@]}"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
APP_DIR="$ROOT_DIR/.build/app/$APP_NAME.app"
ICONSET_DIR="$ROOT_DIR/.build/app/AppIcon.iconset"
ICON_SOURCE="$ROOT_DIR/.build/app/AppIcon-1024.png"
ICON_FILE="$ROOT_DIR/.build/app/AppIcon.icns"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

install -m 755 "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
if [[ "$CONFIGURATION" == release ]]; then
    # SwiftPM's debug map contains absolute source paths. Sign after stripping it.
    xcrun strip -S -no_code_signature_warning "$APP_DIR/Contents/MacOS/$APP_NAME"
fi
install -m 644 "$ROOT_DIR/LICENSE" "$APP_DIR/Contents/Resources/LICENSE"
cp "$ROOT_DIR/Support/Info.plist" "$APP_DIR/Contents/Info.plist"
if [[ -n "${RELEASE_VERSION:-}" ]]; then
    plutil -replace CFBundleShortVersionString -string "$RELEASE_VERSION" "$APP_DIR/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$RELEASE_VERSION" "$APP_DIR/Contents/Info.plist"
fi

if command -v iconutil >/dev/null && command -v sips >/dev/null; then
    rm -rf "$ICONSET_DIR"
    mkdir -p "$ICONSET_DIR"

    swift "$ROOT_DIR/scripts/make-icon.swift" "$ROOT_DIR/Support/AppIcon.png" "$ICON_SOURCE"

    sips -z 16 16 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
    sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
    sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
    sips -z 64 64 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
    sips -z 128 128 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
    sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
    sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
    sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
    sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
    cp "$ICON_SOURCE" "$ICONSET_DIR/icon_512x512@2x.png"
    iconutil -c icns "$ICONSET_DIR" -o "$ICON_FILE"
    cp "$ICON_FILE" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

if command -v codesign >/dev/null; then
    codesign --force --deep --sign - "$APP_DIR" >/dev/null
fi

echo "Built $APP_DIR"
