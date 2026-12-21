#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/toolchain.sh

build_dir="$PWD/build"
mkdir -p "$build_dir"
stage=$(mktemp -d "$build_dir/.BarNest.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/BarNest.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp install.sh "$app/Contents/Resources/install.sh"

for arch in arm64 x86_64; do
    "$BARNEST_SWIFTC" -swift-version 5 -O -sdk "$BARNEST_SDK" \
        -target "$arch-apple-macosx26.0" Sources/*.swift -o "$stage/BarNest-$arch"
done

xcrun lipo -create "$stage/BarNest-arm64" "$stage/BarNest-x86_64" \
    -output "$app/Contents/MacOS/BarNest"
xcrun lipo "$app/Contents/MacOS/BarNest" -verify_arch arm64 x86_64

identity=${BARNEST_SIGN_IDENTITY:--}
if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$app"
else
    codesign --force --sign "$identity" --options runtime --timestamp "$app"
fi
codesign --verify --strict --verbose=2 "$app"
plutil -lint "$app/Contents/Info.plist"

rm -rf "$build_dir/BarNest.app"
mv "$app" "$build_dir/BarNest.app"
echo "$build_dir/BarNest.app"
