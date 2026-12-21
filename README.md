<div align="center">
  <img src="Resources/AppIcon.png" width="96" height="96" alt="BarNest icon">
  <h1>BarNest</h1>
  <p>A minimal menu bar manager for macOS.</p>
  <p><a href="https://github.com/LewisStarkov/BarNest/releases/latest/download/BarNest.dmg"><strong>Download for macOS</strong></a> · macOS 26+ · Apple silicon and Intel</p>
</div>

BarNest keeps rarely used menu bar items out of the way and makes them available whenever you need them. Select the apps you want to hide, then access them from the three-dot icon in your menu bar.

## Screenshots

<p align="center">
  <img src="docs/screenshots/menu-bar.png" width="400" alt="Menu Bar settings showing an example selection of apps">
  <img src="docs/screenshots/general.png" width="400" alt="General behavior and permissions settings">
</p>
<p align="center">
  <img src="docs/screenshots/popover.png" width="300" alt="Popover with six hidden application icons">
</p>

## Features

- Hide selected third-party apps and restore them with a click.
- Reveal individual apps in a compact popover.
- Automatically hide items again after a configurable delay.
- Launch at login and remember your selection.
- Restore items when quitting, with recovery after an interrupted session.
- Native SwiftUI and AppKit interface with light and dark appearance support.

## Installation

Run these three commands in the same Terminal session. Quit BarNest before updating an existing installation.

1. **Download the latest release.**

   ```sh
   BARNEST_TMP="$(mktemp -d)" && \
     curl -fL https://github.com/LewisStarkov/BarNest/releases/latest/download/BarNest.dmg -o "$BARNEST_TMP/BarNest.dmg" && \
     curl -fL https://github.com/LewisStarkov/BarNest/releases/latest/download/BarNest.dmg.sha256 -o "$BARNEST_TMP/BarNest.dmg.sha256"
   ```

2. **Verify and install to Applications.**

   ```sh
   (
     set -e
     cd "$BARNEST_TMP"
     shasum -a 256 -c BarNest.dmg.sha256
     mkdir -p mount
     hdiutil attach -readonly -nobrowse -mountpoint "$PWD/mount" BarNest.dmg
     trap 'hdiutil detach "$PWD/mount"' EXIT
     ditto "$PWD/mount/BarNest.app" /Applications/BarNest.app
   )
   ```

3. **Remove quarantine and launch.**

   ```sh
   codesign --verify --strict /Applications/BarNest.app && \
     xattr -dr com.apple.quarantine /Applications/BarNest.app && \
     open /Applications/BarNest.app
   ```

BarNest is ad hoc signed and has not been notarized by Apple. The final command removes quarantine only from the verified BarNest application. Run it for a release you trust.

On first launch, choose **Grant Access**, select the Control Center preferences file, and select the apps to hide in **Settings → Menu Bar**. Use **Copy File Path** and `Shift-Command-G` in the file picker if needed.

## Usage

Click the ellipsis in your menu bar to open BarNest. Click an app to reveal its item temporarily, use **Show All** to expand the menu bar, or open **Settings** using the gear button. Choose a delay in **General** to control when items are hidden again. Set the delay to **Never** for manual control.

### Permissions

| Permission | Purpose |
| --- | --- |
| Menu Bar Access | Changes the visibility of selected apps through the Control Center preferences. |
| Accessibility (optional) | Opens the revealed app's menu bar menu directly. |

BarNest runs locally. App selections and preferences stay on your Mac. A small recovery file records the switches BarNest changes so they can be restored.

### Compatibility

BarNest requires macOS 26 or later. The release contains a universal binary for Apple silicon and Intel Macs running a supported macOS version. Menu bar hiding and restoration have been tested on macOS 27.3. Runtime verification of hiding on a separate macOS 26 machine is still pending.

Visibility is managed per application. System items and apps absent from the system's tracked menu bar list may be unavailable for hiding. The underlying preferences format is undocumented and may change in a future macOS update.

To uninstall, use **Restore All Icons** in General, disable **Launch at login** if enabled, quit BarNest, and remove it from Applications. Individual items can also be enabled in System Settings → Menu Bar.

## Build from source

Requires macOS with the macOS 26 SDK or newer (Xcode or its Command Line Tools). The project has no third-party runtime dependencies.

```sh
git clone https://github.com/LewisStarkov/BarNest.git
cd BarNest
./build.sh
open build/BarNest.app
```

Run the visibility and recovery tests:

```sh
./test.sh
```

Build an installable, universal DMG and its SHA-256 checksum:

```sh
./package.sh
```

The disk image and checksum are written to `dist/`. See [Releasing](docs/RELEASING.md) for release instructions and [Contributing](CONTRIBUTING.md) for development guidelines.

## License

BarNest is available under the [MIT License](LICENSE).
