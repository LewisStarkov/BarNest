# Releasing BarNest

The source version is stored in `Resources/Info.plist`. Release tags use `vMAJOR.MINOR.PATCH` and must match `CFBundleShortVersionString`.

## Local release

1. Update the version and build number in `Resources/Info.plist` and the changelog.
2. Run `./test.sh` and `./package.sh`.
3. Verify the generated checksum from `dist/` using `shasum -a 256 -c BarNest-<version>.dmg.sha256`.
4. Mount the DMG, verify the app opens on a compatible Mac, and review the release notes.
5. Commit the release and create an annotated tag, for example:

```sh
git tag -a v1.1.3 -m "BarNest 1.1.3"
```

## GitHub Releases

Create the repository on GitHub, push the main branch, and push the release tag:

```sh
git remote add origin git@github.com:LewisStarkov/BarNest.git
git push -u origin main
git push origin v1.1.3
```

The Release workflow runs the tests, builds the universal app, generates the DMG and checksum, and uploads `BarNest.dmg` and `BarNest.dmg.sha256` to a draft GitHub Release. These stable asset names are required by the Terminal installer and in-app updater. Review the draft, edit the release notes if needed, and publish it from the Releases page. The download link in the README points to the latest published release.

A local DMG can also be uploaded to the same draft using the stable names, with the checksum regenerated for `BarNest.dmg`. The workflow refuses to replace assets on a published release.

## Signing and notarization

The default build uses an ad hoc signature. The disk image is usable on compatible Macs, but downloaded builds may require the user to approve the app in Privacy & Security.

For Developer ID distribution, run `BARNEST_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./package.sh` with a valid signing identity installed. Then submit and staple the disk image using Apple's notarization tools, and regenerate its SHA-256 checksum before publishing it. See [Apple's notarization documentation](https://developer.apple.com/documentation/security/notarizing_macos_software_before_distribution).

Signing credentials and notarization authentication belong in the developer's keychain or repository secrets.
