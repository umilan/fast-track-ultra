#!/bin/bash
# Builds "build/UltraMix (M-Audio Fast Track Ultra Mix).app". Needs Apple's command line tools: xcode-select --install
#   ./build.sh              for this Mac
#   ./build.sh --universal  for Apple Silicon and Intel
#   ./build.sh --install    also copies it to /Applications
set -euo pipefail
cd "$(dirname "$0")"
command -v swiftc >/dev/null || { echo "Swift is missing. Run: xcode-select --install"; exit 1; }

ARCHS=$(uname -m); INSTALL=0
for a in "$@"; do case "$a" in
  --universal) ARCHS="arm64 x86_64" ;;
  --install) INSTALL=1 ;;
  *) echo "Unknown option: $a"; exit 2 ;;
esac; done

MIN=14.0; NAME="UltraMix (M-Audio Fast Track Ultra Mix)"; APP="build/$NAME.app"; OBJ=build/obj
VERSION=$(tr -d '[:space:]' < VERSION)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
rm -rf "$APP" "$OBJ"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$OBJ"

SLICES=()
for arch in $ARCHS; do
  echo "Compiling for $arch"
  clang -O2 -Wall -target "$arch-apple-macos$MIN" -Iapp/core/include -c app/core/src/mixer.c -o "$OBJ/mixer-$arch.o"
  swiftc -O -parse-as-library -swift-version 5 -module-name UltraMix -target "$arch-apple-macos$MIN" \
    -import-objc-header app/Bridging.h -Xcc -Iapp/core/include \
    app/Sources/*.swift "$OBJ/mixer-$arch.o" -o "$OBJ/UltraMix-$arch"
  SLICES+=("$OBJ/UltraMix-$arch")
done
lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/UltraMix"

sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" app/Info.plist > "$APP/Contents/Info.plist"
cp -R ui "$APP/Contents/Resources/ui"
cp LICENSE "$APP/Contents/Resources/"
ICON="$OBJ/AppIcon.iconset"; mkdir -p "$ICON"
for s in 16 32 128 256 512; do
  sips -z $s $s app/icon.png --out "$ICON/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) app/icon.png --out "$ICON/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICON" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built $APP ($VERSION)"

if [ "$INSTALL" = 1 ]; then
  # Also removes the copy from 0.1.0, which had another name
  rm -rf "/Applications/$NAME.app" "/Applications/Ultra Mixer.app"
  cp -R "$APP" /Applications/
  echo "Installed in /Applications"
fi
