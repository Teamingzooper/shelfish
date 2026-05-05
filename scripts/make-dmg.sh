#!/usr/bin/env bash
# Builds a release Shelfish.app bundle from the SPM executable, then wraps it
# in a DMG. The DMG is unsigned — recipients need to right-click → Open the
# first time so Gatekeeper allows it.
#
# Output: dist/Shelfish.dmg

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

APP_NAME="Shelfish"
DIST_DIR="$REPO_ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
DMG_STAGE="$DIST_DIR/dmg-stage"
DMG_PATH="$DIST_DIR/$APP_NAME.dmg"

echo "==> Cleaning $DIST_DIR"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

echo "==> Building release executable (universal binary)"
swift build -c release --arch arm64 --arch x86_64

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

# Tell macOS this is a bundled app.
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

echo "==> Code-signing with ad-hoc identity (required on Apple Silicon)"
codesign --force --deep --sign - "$APP_DIR" || {
    echo "ad-hoc signing failed; the .app may not launch on Apple Silicon" >&2
}

echo "==> Building DMG"
mkdir -p "$DMG_STAGE"
cp -R "$APP_DIR" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

rm -rf "$DMG_STAGE"

echo ""
echo "Done."
echo "  App: $APP_DIR"
echo "  DMG: $DMG_PATH"
echo ""
echo "Note: this DMG is unsigned. Recipients must right-click → Open"
echo "      Shelfish.app the first time, since Gatekeeper would otherwise refuse."
