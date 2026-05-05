#!/usr/bin/env bash
# Builds a release Shelfish.app bundle from the SPM executable, embeds the
# app icon, then wraps it in a styled, branded DMG (custom background image,
# arranged icons, no toolbar, drag-to-Applications layout).
#
# The DMG is unsigned — recipients need to right-click → Open the first time
# so Gatekeeper allows it.
#
# Output: dist/Shelfish.dmg

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

APP_NAME="Shelfish"
VOL_NAME="Shelfish"
DIST_DIR="$REPO_ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
DMG_STAGE="$DIST_DIR/dmg-stage"
DMG_RW="$DIST_DIR/$APP_NAME-rw.dmg"
DMG_PATH="$DIST_DIR/$APP_NAME.dmg"
ASSETS_DIR="$REPO_ROOT/assets"
ICNS="$ASSETS_DIR/AppIcon.icns"
DMG_BG="$ASSETS_DIR/dmg-background.png"

echo "==> Cleaning $DIST_DIR"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# Generate brand assets if they're missing or stale.
if [ ! -f "$ICNS" ] || [ ! -f "$DMG_BG" ]; then
    echo "==> Generating brand assets (icon + DMG background)"
    swift "$REPO_ROOT/scripts/render-assets.swift"
fi

echo "==> Building release executable (universal binary)"
swift build -c release --arch arm64 --arch x86_64 >/dev/null

EXEC_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
if [ ! -f "$EXEC_PATH" ]; then
    echo "Could not find executable at $EXEC_PATH" >&2
    exit 1
fi

echo "==> Constructing $APP_NAME.app bundle"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$EXEC_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"

cp "$REPO_ROOT/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ICNS" "$APP_DIR/Contents/Resources/AppIcon.icns"

# Tell macOS this is a bundled app.
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

echo "==> Code-signing with ad-hoc identity (required on Apple Silicon)"
codesign --force --deep --sign - "$APP_DIR" || {
    echo "ad-hoc signing failed; the .app may not launch on Apple Silicon" >&2
}

echo "==> Staging DMG contents"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE/.background"
cp -R "$APP_DIR" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
cp "$DMG_BG" "$DMG_STAGE/.background/background.png"

echo "==> Creating writable DMG"
rm -f "$DMG_RW"
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size 100m \
    "$DMG_RW" >/dev/null

echo "==> Mounting and styling"
# Defensive: detach any leftover mount under our volume name (e.g. from a
# previous failed run that left "/Volumes/Shelfish" attached). Otherwise
# this mount lands at "/Volumes/Shelfish 1" and the AppleScript can't find it.
for stale in "/Volumes/$VOL_NAME" "/Volumes/$VOL_NAME 1" "/Volumes/$VOL_NAME 2"; do
    if [ -d "$stale" ]; then
        hdiutil detach "$stale" -force 2>/dev/null || true
    fi
done

# Mount under /Volumes/$VOL_NAME so the AppleScript `tell disk "Shelfish"`
# resolves cleanly. Mounting at a custom path makes Finder's "disk" lookup
# unreliable.
hdiutil attach "$DMG_RW" -readwrite -noverify -noautoopen >/dev/null
MOUNT_DIR="/Volumes/$VOL_NAME"

# Wait for Finder to index the mount.
for _ in 1 2 3 4 5; do
    if [ -d "$MOUNT_DIR" ]; then break; fi
    sleep 1
done

# Apply layout via AppleScript / Finder.
osascript <<EOF
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set sidebar width of container window to 0
        set the bounds of container window to {200, 120, 860, 520}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        set position of item "$APP_NAME.app" of container window to {180, 200}
        set position of item "Applications" of container window to {480, 200}
        update without registering applications
        delay 2
        close
    end tell
end tell
EOF

# Make sure Finder's metadata writes are flushed before we detach.
sync
sleep 2

echo "==> Detaching"
hdiutil detach "$MOUNT_DIR" -force >/dev/null

echo "==> Compressing to final DMG"
rm -f "$DMG_PATH"
hdiutil convert "$DMG_RW" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH" >/dev/null
rm -f "$DMG_RW"
rm -rf "$DMG_STAGE"

echo ""
echo "Done."
echo "  App: $APP_DIR"
echo "  DMG: $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
echo ""
echo "Note: this DMG is unsigned. Recipients must right-click → Open"
echo "      Shelfish.app the first time, since Gatekeeper would otherwise refuse."
