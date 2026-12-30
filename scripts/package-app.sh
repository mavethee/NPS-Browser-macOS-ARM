#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-2.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-200}"
BUNDLE_ID="${BUNDLE_ID:-JK3Y.NPS-Browser}"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="NPS Browser.app"
APP_DIR="$DIST_DIR/$APP_NAME"

cd "$ROOT_DIR"

# If running under CLT with macOS 27 SDK lacking SwiftUIMacros plugin, fall back to installed macOS 26 SDK
if [[ -z "${SDKROOT:-}" ]] && [[ ! -d "/Applications/Xcode.app" ]]; then
  if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    echo "==> Using CLT SDK: $SDKROOT"
  fi
fi

echo "==> Building NPSBrowser (arm64 release)..."
swift build -c release --arch arm64
BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/NPSBrowser"

echo "==> Assembling $APP_NAME..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/NPS Browser"
chmod +x "$APP_DIR/Contents/MacOS/NPS Browser"

BIN_DIR="$(dirname "$BIN_PATH")"
if [[ -d "$BIN_DIR/NPSBrowser_NPSBrowser.bundle" ]]; then
  cp -R "$BIN_DIR/NPSBrowser_NPSBrowser.bundle" "$APP_DIR/Contents/Resources/"
fi

cp "$ROOT_DIR/Sources/NPSBrowser/Resources/pkg2zip" "$APP_DIR/Contents/Resources/pkg2zip"
chmod +x "$APP_DIR/Contents/Resources/pkg2zip"
cp "$ROOT_DIR/Sources/NPSBrowser/Resources/no-image.png" "$APP_DIR/Contents/Resources/no-image.png"

for lproj in en.lproj pl.lproj zh-Hans.lproj; do
  cp -R "$ROOT_DIR/Sources/NPSBrowser/Resources/$lproj" "$APP_DIR/Contents/Resources/"
done

# Generate AppIcon.icns from Assets.xcassets PNGs
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
ASSETS_ICON="$ROOT_DIR/NPS Browser/Assets.xcassets/AppIcon.appiconset"
if [[ -d "$ASSETS_ICON" ]]; then
  cp "$ASSETS_ICON/NPS_16.png" "$ICONSET_DIR/icon_16x16.png"
  cp "$ASSETS_ICON/NPS_16x2.png" "$ICONSET_DIR/icon_16x16@2x.png"
  cp "$ASSETS_ICON/NPS_32.png" "$ICONSET_DIR/icon_32x32.png"
  cp "$ASSETS_ICON/NPS_32x2.png" "$ICONSET_DIR/icon_32x32@2x.png"
  cp "$ASSETS_ICON/NPS_128.png" "$ICONSET_DIR/icon_128x128.png"
  cp "$ASSETS_ICON/NPS_128x2.png" "$ICONSET_DIR/icon_128x128@2x.png"
  cp "$ASSETS_ICON/NPS_256.png" "$ICONSET_DIR/icon_256x256.png"
  cp "$ASSETS_ICON/NPS_256x2.png" "$ICONSET_DIR/icon_256x256@2x.png"
  cp "$ASSETS_ICON/NPS_512.png" "$ICONSET_DIR/icon_512x512.png"
  cp "$ASSETS_ICON/NPS_1024.png" "$ICONSET_DIR/icon_512x512@2x.png"
  iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
rm -rf "$(dirname "$ICONSET_DIR")"

sed \
  -e "s/\$(DEVELOPMENT_LANGUAGE)/en/g" \
  -e "s/\$(EXECUTABLE_NAME)/NPS Browser/g" \
  -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" \
  -e "s/\$(PRODUCT_NAME)/NPS Browser/g" \
  -e "s/\$(MARKETING_VERSION)/$VERSION/g" \
  -e "s/\$(CURRENT_PROJECT_VERSION)/$BUILD_NUMBER/g" \
  -e "s/\$(MACOSX_DEPLOYMENT_TARGET)/14.0/g" \
  "$ROOT_DIR/NPS Browser/Info.plist" > "$APP_DIR/Contents/Info.plist"

codesign --force --sign - "$APP_DIR/Contents/Resources/pkg2zip"
codesign --force --deep --sign - "$APP_DIR"

echo "==> Packaged: $APP_DIR"
file "$APP_DIR/Contents/MacOS/NPS Browser"
file "$APP_DIR/Contents/Resources/pkg2zip"

if [[ "${CREATE_DMG:-0}" == "1" ]]; then
  DMG_PATH="$DIST_DIR/NPS-Browser-${VERSION}-arm64.dmg"
  STAGING="$(mktemp -d)"
  cp -R "$APP_DIR" "$STAGING/"
  ln -s /Applications "$STAGING/Applications"
  rm -f "$DMG_PATH"
  if diskutil image create from --help 2>&1 | grep -q -- '--volumeName'; then
    diskutil image create from --volumeName "NPS Browser $VERSION" --format UDZO "$STAGING" "$DMG_PATH"
  else
    hdiutil create -volname "NPS Browser $VERSION" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"
  fi
  rm -rf "$STAGING"
  echo "==> Created DMG: $DMG_PATH"
fi
