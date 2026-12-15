#!/bin/bash
# Builds "M913 Port.app" from the Swift package and signs it ad hoc.
# Usage: ./scripts/build_app.sh            (from the mac/ folder)
set -euo pipefail
cd "$(dirname "$0")/.."

# Universal (Apple silicon + Intel) when the toolchain allows it, else the native arch.
if swift build -c release --arch arm64 --arch x86_64; then
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/M913Port"
else
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/M913Port"
fi

APP="build/M913 Port.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/M913Port"
cp scripts/Info.plist "$APP/Contents/Info.plist"

# App icon: every size macOS wants, made from the 1024 px master.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size scripts/icon/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
  sips -z $((size * 2)) $((size * 2)) scripts/icon/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Ad hoc signature with an explicit designated requirement. macOS ties Input
# Monitoring and Accessibility grants to the designated requirement; an ad hoc
# signature's default one is the exact code hash, which changes every build and
# silently voids the grants. Naming the bundle identifier instead keeps the
# grants valid from one build to the next.
codesign --force --deep --sign - \
  --requirements '=designated => identifier "local.mouseport.m913"' "$APP"
codesign --display --requirements - "$APP"

echo "Built: $(pwd)/$APP"
echo "Install: cp -R \"$APP\" /Applications/"
