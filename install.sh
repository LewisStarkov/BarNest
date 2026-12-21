#!/bin/bash
set -euo pipefail

release_url="https://github.com/LewisStarkov/BarNest/releases/latest/download"
app_path="/Applications/BarNest.app"
update_version=""
result_file=""
failure_message="Could not install the update. Try again."

fail() {
    failure_message="$*"
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [[ $# -ne 0 ]]; then
    [[ $# -eq 2 && "$1" == "--update" && "$2" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] ||
        fail "Usage: install.sh [--update VERSION]"
    update_version="$2"
    release_url="https://github.com/LewisStarkov/BarNest/releases/download/v$update_version"
    result_file="$HOME/Library/Application Support/BarNest/update-result.txt"
fi

[[ "$(uname -s)" == Darwin ]] || fail "BarNest requires macOS."
macos_version=$(/usr/bin/sw_vers -productVersion)
(( ${macos_version%%.*} >= 26 )) || fail "BarNest requires macOS 26 or later."

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/barnest-install.XXXXXX")
mount_dir="$work_dir/mount"
install_stage=""
mounted=false
installed=false
use_sudo=false
restart_on_failure=false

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
        if /usr/sbin/diskutil eject "$mount_dir" >/dev/null 2>&1; then
            mounted=false
        else
            printf 'Could not detach %s\n' "$mount_dir" >&2
        fi
    fi
    if [[ "$mounted" == false ]]; then
        rm -rf "$work_dir"
    fi
    if [[ "$status" != 0 && -n "$result_file" ]]; then
        printf '%s\n' "$failure_message" > "$result_file"
        if [[ "$restart_on_failure" == true && -d "$app_path" ]] && ! pgrep -ax BarNest >/dev/null; then
            open "$app_path" --args --show-updates
        fi
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ -n "$update_version" ]]; then
    [[ -w /Applications ]] || fail "Run the Terminal installer to update BarNest with administrator access."
    printf 'Downloading BarNest %s...\n' "$update_version"
else
    printf 'Downloading the latest BarNest release...\n'
fi
curl --fail --location --retry 3 --silent --show-error \
    "$release_url/BarNest.dmg" -o "$work_dir/BarNest.dmg"
curl --fail --location --retry 3 --silent --show-error \
    "$release_url/BarNest.dmg.sha256" -o "$work_dir/BarNest.dmg.sha256"
(cd "$work_dir" && shasum -a 256 -c BarNest.dmg.sha256)

printf 'Preparing the application...\n'
mkdir "$mount_dir"
attach_help=$(/usr/sbin/diskutil image attach --help 2>&1 || true)
if [[ "$attach_help" == *"--mountOptions"* && "$attach_help" == *"--mountPoint"* ]]; then
    /usr/sbin/diskutil image attach --readOnly --mountOptions nobrowse --mountPoint "$mount_dir" "$work_dir/BarNest.dmg" >/dev/null
elif [[ "$attach_help" == *"-readOnly"* && "$attach_help" == *"-mountPoint"* && "$attach_help" == *"-nobrowse"* ]]; then
    /usr/sbin/diskutil image attach -readOnly -nobrowse -mountPoint "$mount_dir" "$work_dir/BarNest.dmg" >/dev/null
else
    hdiutil attach -readonly -nobrowse -mountpoint "$mount_dir" "$work_dir/BarNest.dmg" >/dev/null
fi
mounted=true
source_app="$mount_dir/BarNest.app"
[[ -d "$source_app" ]] || fail "The disk image does not contain BarNest.app."
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$source_app/Contents/Info.plist")
[[ "$bundle_id" == local.barnest.app ]] || fail "Unexpected application bundle identifier."
if [[ -n "$update_version" ]]; then
    bundle_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source_app/Contents/Info.plist")
    [[ "$bundle_version" == "$update_version" ]] || fail "The downloaded version does not match the selected release."
fi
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
/usr/sbin/diskutil eject "$mount_dir" >/dev/null
mounted=false

# The updater runs as a child of BarNest, so include ancestor processes.
if pgrep -ax BarNest >/dev/null; then
    restart_on_failure=true
    printf 'Closing the running BarNest instance...\n'
    /usr/bin/osascript -l JavaScript <<'JXA' >/dev/null
ObjC.import('AppKit');
const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier('local.barnest.app');
for (let index = 0; index < Number(apps.count); index++) {
    apps.objectAtIndex(index).terminate;
}
JXA
    for ((attempt = 0; attempt < 50; attempt++)); do
        if ! pgrep -ax BarNest >/dev/null; then break; fi
        sleep 0.2
    done
    if pgrep -ax BarNest >/dev/null; then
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
if [[ -n "$result_file" ]]; then
    printf 'Updated to BarNest %s.\n' "$update_version" > "$result_file"
    open "$app_path" --args --show-updates
else
    open "$app_path" --args --show-settings
fi
installed=true
printf 'BarNest is installed at %s\n' "$app_path"
