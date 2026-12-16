#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
tag="${1:-v$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)}"
if [[ ! "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "Expected a version tag like v1.2.3" >&2
    exit 1
fi
version="${tag#v}"
archive="StrongPassword-$version-macOS-universal.zip"
CONFIGURATION=release UNIVERSAL=1 RELEASE_VERSION="$version" ./scripts/build-app.sh

# Create a new archive from an explicit file list. Never recurse over a build tree.
stage="$(mktemp -d "$root/.build/release.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app=StrongPassword.app
(
    cd .build/app
    /usr/bin/zip -X -q -MM "$stage/$archive" \
        "$app/Contents/Info.plist" \
        "$app/Contents/MacOS/StrongPassword" \
        "$app/Contents/Resources/AppIcon.icns" \
        "$app/Contents/Resources/LICENSE" \
        "$app/Contents/_CodeSignature/CodeResources"
)

# Check the exact files that will be distributed, including the executable bit.
(
    cd "$stage"
    /usr/bin/unzip -q "$archive"
    binary="$app/Contents/MacOS/StrongPassword"
    test -x "$binary"
    if LC_ALL=C grep -aFq '/Users/' "$binary"; then
        echo "Refusing to distribute a binary with a macOS user directory path" >&2
        exit 1
    fi
    test -s "$app/Contents/Resources/AppIcon.icns"
    cmp "$root/LICENSE" "$app/Contents/Resources/LICENSE"
    test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
    xcrun lipo "$binary" -verify_arch arm64 x86_64
    codesign --verify --strict --all-architectures --verbose "$app"
    shasum -a 256 "$archive" > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)

mkdir -p .build/dist
mv "$stage/$archive" "$stage/SHA256SUMS" .build/dist/
echo "Created .build/dist/$archive"
