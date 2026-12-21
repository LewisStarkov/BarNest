#!/bin/bash
set -euo pipefail

release_url="https://github.com/LewisStarkov/BarNest/releases/latest/download"
app_path="/Applications/BarNest.app"

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)" == Darwin ]] || fail "BarNest requires macOS."
macos_version=$(/usr/bin/sw_vers -productVersion)
(( ${macos_version%%.*} >= 26 )) || fail "BarNest requires macOS 26 or later."

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/barnest-install.XXXXXX")
mount_dir="$work_dir/mount"
install_stage=""
mounted=false
installed=false
use_sudo=false

install_as_needed() {
    if [[ "$use_sudo" == true ]]; then
        sudo "$@"
    else
        "$@"
    fi
}

cleanup() {
    local status=$?
    trap - EXIT
    set +e

    if [[ -n "$install_stage" ]]; then
        local previous="$install_stage/Previous.app"
        # Restore the previous bundle if installation fails after it was moved.
        if [[ "$installed" == false && ( -e "$previous" || -L "$previous" ) ]]; then
            if [[ -e "$app_path" && ! -e "$install_stage/BarNest.app" ]]; then
                install_as_needed mv "$app_path" "$install_stage/Failed.app"
            fi
            if [[ ! -e "$app_path" && ! -L "$app_path" ]]; then
                install_as_needed mv "$previous" "$app_path"
            fi
        fi
        if [[ "$installed" == true || ( ! -e "$previous" && ! -L "$previous" ) ]]; then
            install_as_needed rm -rf "$install_stage"
        else
            printf 'Previous application preserved at %s\n' "$previous" >&2
        fi
    fi

    if [[ "$mounted" == true ]]; then
        if hdiutil detach "$mount_dir" >/dev/null 2>&1; then
            mounted=false
        else
            printf 'Could not detach %s\n' "$mount_dir" >&2
        fi
    fi
    if [[ "$mounted" == false ]]; then
        rm -rf "$work_dir"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

printf 'Downloading the latest BarNest release...\n'
curl --fail --location --retry 3 --silent --show-error \
    "$release_url/BarNest.dmg" -o "$work_dir/BarNest.dmg"
curl --fail --location --retry 3 --silent --show-error \
    "$release_url/BarNest.dmg.sha256" -o "$work_dir/BarNest.dmg.sha256"
(cd "$work_dir" && shasum -a 256 -c BarNest.dmg.sha256)

printf 'Preparing the application...\n'
mkdir "$mount_dir"
hdiutil attach -readonly -nobrowse -mountpoint "$mount_dir" "$work_dir/BarNest.dmg" >/dev/null
mounted=true
source_app="$mount_dir/BarNest.app"
[[ -d "$source_app" ]] || fail "The disk image does not contain BarNest.app."
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$source_app/Contents/Info.plist")
[[ "$bundle_id" == local.barnest.app ]] || fail "Unexpected application bundle identifier."
codesign --verify --strict "$source_app"

if [[ ! -w /Applications ]]; then
    printf 'Administrator access is required to install in /Applications.\n'
    sudo -v
    use_sudo=true
fi

# Stage and verify the complete application before replacing an existing copy.
install_stage=$(install_as_needed mktemp -d /Applications/.BarNest-install.XXXXXX)
install_as_needed ditto "$source_app" "$install_stage/BarNest.app"
codesign --verify --strict "$install_stage/BarNest.app"
hdiutil detach "$mount_dir" >/dev/null
mounted=false

if pgrep -x BarNest >/dev/null; then
    printf 'Closing the running BarNest instance...\n'
    /usr/bin/osascript -l JavaScript <<'JXA' >/dev/null
ObjC.import('AppKit');
const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier('local.barnest.app');
for (let index = 0; index < Number(apps.count); index++) {
    apps.objectAtIndex(index).terminate;
}
JXA
    for ((attempt = 0; attempt < 50; attempt++)); do
        if ! pgrep -x BarNest >/dev/null; then break; fi
        sleep 0.2
    done
    if pgrep -x BarNest >/dev/null; then
        fail "Quit BarNest and run the installer again."
    fi
fi

printf 'Installing BarNest in /Applications...\n'
if [[ -e "$app_path" || -L "$app_path" ]]; then
    install_as_needed mv "$app_path" "$install_stage/Previous.app"
fi
install_as_needed mv "$install_stage/BarNest.app" "$app_path"
codesign --verify --strict "$app_path"
install_as_needed xattr -dr com.apple.quarantine "$app_path"

printf 'Opening BarNest settings...\n'
open "$app_path" --args --show-settings
installed=true
printf 'BarNest is installed at %s\n' "$app_path"
