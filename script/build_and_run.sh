#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="CodexUsageMonitor"
BUNDLE_ID="com.silkrd.uma"
MIN_SYSTEM_VERSION="14.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"

# Xcode carries the SwiftUI macro plugins; Command Line Tools does not, so an
# unset DEVELOPER_DIR fails every @State with "plugin for module
# 'SwiftUIMacros' not found". The beta is what package_uma014_rc.py uses;
# without it, the Xcode chosen with xcode-select does.
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
  [[ -d "$DEVELOPER_DIR" ]] || DEVELOPER_DIR="$(/usr/bin/xcode-select -p)"
fi
[[ -d "$DEVELOPER_DIR" ]] || {
  printf '%s\n' "UMA_DEVELOPER_DIR_UNAVAILABLE $DEVELOPER_DIR" >&2
  exit 2
}
export DEVELOPER_DIR

SDK_PATH="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"
SWIFT_BIN="$(/usr/bin/xcrun --find swift)"

# Build products must stay off the iCloud-synced Desktop: the file provider
# re-stamps com.apple.FinderInfo on the generated resource bundle, and codesign
# then refuses it ("resource fork, Finder information, or similar detritus not
# allowed"). Clearing the attribute does not stick. Override with
# UMA_BUILD_CACHE_DIR to point at another non-synced volume.
CACHE_DIR="${UMA_BUILD_CACHE_DIR:-$HOME/Library/Caches/com.silkrd.uma/build}"
BUILD_DIR="$CACHE_DIR/build"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/CodexUsageMonitor.XXXXXX")"
APP_BUNDLE="$STAGING_DIR/$APP_NAME.app"
FINAL_APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
APP_ICON_SOURCE="$ROOT_DIR/Assets/AppIcon.icns"
VERSION_READER="$ROOT_DIR/script/read_uma_product_version.sh"
MARKETING_VERSION="$("$VERSION_READER" Development.MarketingVersion)"
BUILD_NUMBER="$("$VERSION_READER" ReleaseCandidate.BuildNumber)"

trap 'rm -rf "$STAGING_DIR"' EXIT

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

cd "$ROOT_DIR"
mkdir -p "$CACHE_DIR/clang" "$CACHE_DIR/swiftpm" "$BUILD_DIR"
export SDKROOT="${SDKROOT:-$SDK_PATH}"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_DIR/swiftpm"

for product in "$APP_NAME" ClaudeStatusLineRelay HESectoriumControl AUVChromeBridge; do
  "$SWIFT_BIN" build --disable-sandbox --scratch-path "$BUILD_DIR" --product "$product"
done
BIN_DIR="$("$SWIFT_BIN" build --disable-sandbox --scratch-path "$BUILD_DIR" --show-bin-path)"

# The same parts in the same places as the release package
# (package_uma014_rc.py): without them the app has no agent logos, no Claude
# Local Smart and no Sectorium.
APP_HELPERS="$APP_CONTENTS/Helpers"
SECTORIUM_SOURCE="$ROOT_DIR/Configuration/HESectorium"
mkdir -p "$APP_MACOS" "$APP_HELPERS" "$APP_RESOURCES/AgentLogos" "$APP_RESOURCES/HESectorium"
install -m 755 "$BIN_DIR/$APP_NAME" "$APP_BINARY"
install -m 755 "$BIN_DIR/ClaudeStatusLineRelay" "$BIN_DIR/HESectoriumControl" "$BIN_DIR/AUVChromeBridge" "$APP_HELPERS/"
python3 "$ROOT_DIR/script/chrome_extension.py" "$ROOT_DIR" "$APP_RESOURCES/ChromeCompanion/AUV Browser Companion" >/dev/null
install -m 644 "$APP_ICON_SOURCE" "$APP_RESOURCES/AppIcon.icns"
install -m 644 "$ROOT_DIR"/Assets/AgentLogos/{codex,claude-code,workbuddy,antigravity,gemini,libtv,grok,jimeng}.svg \
  "$APP_RESOURCES/AgentLogos/"
install -m 700 "$SECTORIUM_SOURCE/dev-apfs-mount" "$SECTORIUM_SOURCE/he-eject" "$APP_RESOURCES/HESectorium/"
install -m 600 "$SECTORIUM_SOURCE/com.juliushe.dev-apfs-mounter.plist" \
  "$SECTORIUM_SOURCE/storage-identity.json" "$APP_RESOURCES/HESectorium/"
/usr/bin/ditto "$BIN_DIR/CodexUsageMonitor_CodexUsageUI.bundle" \
  "$APP_RESOURCES/CodexUsageMonitor_CodexUsageUI.bundle"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>AUV</string>
  <key>CFBundleDisplayName</key>
  <string>AUV</string>
  <key>CFBundleShortVersionString</key>
  <string>$MARKETING_VERSION</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_NUMBER</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

/usr/bin/xattr -cr "$APP_BUNDLE"
/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE"
/bin/rm -rf "$FINAL_APP_BUNDLE"
/usr/bin/ditto "$APP_BUNDLE" "$FINAL_APP_BUNDLE"
/usr/bin/xattr -cr "$FINAL_APP_BUNDLE"
/usr/bin/codesign --verify --deep "$FINAL_APP_BUNDLE"

open_app() {
  /usr/bin/open -n "$FINAL_APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
