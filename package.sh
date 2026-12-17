#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
APP="build/Abrakabook.app"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  [ -n "${SIGN_IDENTITY:-}" ] || { echo "NOTARY_PROFILE needs SIGN_IDENTITY (notarization requires a Developer ID signature)" >&2; exit 1; }
  echo "Notarizing the app…"
  ditto -c -k --keepParent "$APP" build/notarize.zip
  xcrun notarytool submit build/notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
  rm build/notarize.zip
  xcrun stapler staple "$APP"
fi

echo "Packing…"
rm -rf build/dmg build/Abrakabook.dmg build/Abrakabook.zip
mkdir build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname Abrakabook -srcfolder build/dmg -ov -format UDZO build/Abrakabook.dmg
rm -rf build/dmg
ditto -c -k --keepParent "$APP" build/Abrakabook.zip

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit build/Abrakabook.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple build/Abrakabook.dmg
fi

echo "Built build/Abrakabook.dmg ($(du -sh build/Abrakabook.dmg | cut -f1)) and build/Abrakabook.zip ($(du -sh build/Abrakabook.zip | cut -f1))"
