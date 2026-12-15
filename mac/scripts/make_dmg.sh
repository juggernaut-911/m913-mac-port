#!/bin/bash
# Packs build/M913 Port.app into build/M913-Port.dmg: open it, drag the app onto Applications.
# Usage: ./scripts/make_dmg.sh            (from the mac/ folder, after build_app.sh)
set -euo pipefail
cd "$(dirname "$0")/.."

STAGE="build/dmg"
rm -rf "$STAGE" build/M913-Port.dmg
mkdir -p "$STAGE"
cp -R "build/M913 Port.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/First launch.txt" <<'TXT'
Installing M913 Port

1. Drag "M913 Port" onto the Applications folder in this window.
2. Open it from Applications. macOS will say it cannot check the app, because it is
   not from the App Store. Click Done.
3. Open System Settings > Privacy & Security, scroll down, and click "Open Anyway"
   next to M913 Port. Confirm with your password or Touch ID.
4. The app then asks for Input Monitoring and Accessibility. Turn both on for M913 Port.

After installing a newer version you may need to turn those two permissions off and
on again, because each build has a fresh signature.
TXT

hdiutil create -volname "M913 Port" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ build/M913-Port.dmg
echo "Built: $(pwd)/build/M913-Port.dmg"
