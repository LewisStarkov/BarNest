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
create_help=$(/usr/sbin/diskutil image create from --help 2>&1 || true)
if [[ "$create_help" == *"--volumeName"* && "$create_help" == *"--format"* ]]; then
    /usr/sbin/diskutil image create from --volumeName "BarNest $version" --format UDZO "$stage" "$stage.dmg"
    mv -f "$stage.dmg" "$PWD/dist/$name"
else
    hdiutil create -volname "BarNest $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$PWD/dist/$name"
fi
hdiutil verify "dist/$name"

(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "dist/$name"
echo "dist/$name.sha256"
