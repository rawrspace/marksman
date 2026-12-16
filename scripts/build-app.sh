#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product SafariLinkwardenSync
bin_path="$(swift build -c release --show-bin-path)"
app="dist/Marksman.app"
rm -rf "dist/SafariLinkwardenSync.app" "dist/Safari-Linkwarden Sync.app"  # pre-rename bundles
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/usr/bin/install -m 755 "$bin_path/SafariLinkwardenSync" "$app/Contents/MacOS/SafariLinkwardenSync"
/usr/bin/install -m 644 Packaging/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
/usr/bin/install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
# A stable identity keeps macOS privacy grants (Full Disk Access) across rebuilds;
# ad-hoc signatures are keyed to the binary hash and lose them every build.
identity="${SIGN_IDENTITY:-SafariLinkwardenSync Local}"
if ! /usr/bin/security find-identity -p codesigning | grep -q "\"$identity\""; then
    printf 'warning: signing identity "%s" not found; using ad-hoc (Full Disk Access must be re-granted)\n' "$identity" >&2
    identity="-"
fi
/usr/bin/codesign --force --sign "$identity" --options runtime --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
printf 'Built and locally signed: %s\n' "$PWD/$app"
