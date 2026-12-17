#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Abrakabook.app"
RES="$APP/Contents/Resources"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$RES"

echo "Compiling…"
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -parse-as-library \
    -target "$ARCH-apple-macos12.0" \
    -sdk "$(xcrun --show-sdk-path --sdk macosx)" \
    Sources/*.swift \
    -o "build/Abrakabook-$ARCH"
done
lipo -create build/Abrakabook-arm64 build/Abrakabook-x86_64 -output "$APP/Contents/MacOS/Abrakabook"
rm build/Abrakabook-arm64 build/Abrakabook-x86_64

cp -X Info.plist "$APP/Contents/Info.plist"
# VERSION (for example 1.2.0) and BUILD_NUMBER come from the release workflow; local builds keep the plist's values.
if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER:-$VERSION}" "$APP/Contents/Info.plist"
fi
cp -RX Resources/vm "$RES/vm"
find "$RES/vm" -name __pycache__ -prune -exec rm -rf {} +

iconset=build/AppIcon.iconset
mkdir -p "$iconset"
for s in 16 32 128 256; do
  sips -z "$s" "$s" Resources/icons/abrakabook_icon.png --out "$iconset/icon_${s}x${s}.png" >/dev/null
  sips -z "$((s * 2))" "$((s * 2))" Resources/icons/abrakabook_icon.png --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$RES/AppIcon.icns"
rm -r "$iconset"
# The toolbar icon is a square, padded, white-on-transparent glyph: used as a template image, so macOS tints it.
sips -z 18 18 Resources/icons/abrakabook_toolbar_icon.png --out "$RES/MenuBarIcon.png" >/dev/null
sips -z 36 36 Resources/icons/abrakabook_toolbar_icon.png --out "$RES/MenuBarIcon@2x.png" >/dev/null

IDENTITY="${SIGN_IDENTITY:--}"
OPTS=()
if [ "$IDENTITY" != "-" ]; then OPTS=(--options runtime --timestamp); fi
codesign --force --deep --sign "$IDENTITY" ${OPTS[@]+"${OPTS[@]}"} "$APP"
codesign --force --sign "$IDENTITY" ${OPTS[@]+"${OPTS[@]}"} --entitlements VM.entitlements "$APP"

echo "Built $APP ($(du -sh "$APP" | cut -f1))"
echo "Run it with:  open $APP"
echo "Install it:   cp -R $APP /Applications/"
