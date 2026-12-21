#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
name="BarNest-$version.dmg"
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.BarNest.XXXXXX")
trap 'rm -rf "$stage"' EXIT

ditto build/BarNest.app "$stage/BarNest.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "BarNest $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$PWD/dist/$name"
hdiutil verify "dist/$name"

(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "dist/$name"
echo "dist/$name.sha256"
