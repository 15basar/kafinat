#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${BUILD_CONFIG:-release}"

swift build -c "$CONFIG" --product Kafinaat
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP_DIR="$ROOT_DIR/build.noindex/Kafinat.app"   # .noindex: Spotlight skips this folder
INSTALL_DIR="$HOME/Applications/Kafinat.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/Kafinaat" "$MACOS_DIR/Kafinat"   # product keeps its internal name; the app executable is Kafinat
chmod +x "$MACOS_DIR/Kafinat"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
# App icon: prefer the Icon Composer document (light + dark appearance), fall back to the asset catalog / .icns
ICON_TMP="$(mktemp -d)"
ICON_SRC="$ROOT_DIR/Resources/AppIcon.icon"
[[ -d "$ICON_SRC" ]] || ICON_SRC="$ROOT_DIR/Resources/Assets.xcassets"
MIN_TARGET="14.0"; [[ "$ICON_SRC" == *.icon ]] && MIN_TARGET="26.0"
if xcrun actool "$ICON_SRC" --compile "$ICON_TMP" --platform macosx \
     --minimum-deployment-target "$MIN_TARGET" --app-icon AppIcon \
     --output-partial-info-plist "$ICON_TMP/partial.plist" >/dev/null 2>&1 && [[ -f "$ICON_TMP/Assets.car" ]]; then
  cp "$ICON_TMP/Assets.car" "$RESOURCES_DIR/Assets.car"
  cp "$ICON_TMP/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
else
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
rm -rf "$ICON_TMP"
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

xattr -cr "$APP_DIR" 2>/dev/null || true
codesign --force --deep --sign - "$APP_DIR"

# Install the single user-visible copy (so Spotlight/Launchpad show exactly one Kafinat)
mkdir -p "$HOME/Applications"
# Never quit a running Kafinat on rebuild: its caffeinate session would die with it.
# Set RESTART=1 to quit it deliberately; otherwise relaunch it yourself when convenient.
if [[ "${RESTART:-0}" == "1" ]]; then
  pkill -x Kafinat 2>/dev/null || true
fi
rm -rf "$INSTALL_DIR"
ditto "$APP_DIR" "$INSTALL_DIR"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_DIR" >/dev/null 2>&1 || true

echo "Built $APP_DIR"
echo "Installed $INSTALL_DIR"
