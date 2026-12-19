#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [ "$(uname -s)" != "Darwin" ]; then
  echo "Cần môi trường macOS có Xcode hoặc GitHub Actions macOS để biên dịch."
  exit 1
fi
command -v swiftc >/dev/null || { echo 'Cần Xcode / Swift'; exit 1; }
APP="build/YouTube MultiScreen Pro.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Effects" build/architectures
cp Effects/*.wav "$APP/Contents/Resources/Effects/"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/Remote.html Resources/apple-touch-icon.png Resources/AppIcon.icns "$APP/Contents/Resources/"
export MACOSX_DEPLOYMENT_TARGET=11.0
for ARCH in x86_64 arm64; do
  echo "Compiling $ARCH..."
  swiftc -swift-version 5 -O -target "${ARCH}-apple-macosx11.0" -framework AppKit -framework WebKit -framework AVFoundation -framework Speech -framework CryptoKit -framework IOKit -framework Network -framework CoreImage Sources/*.swift -o "build/architectures/YouTubeMultiScreenPro-${ARCH}"
done
lipo -create build/architectures/YouTubeMultiScreenPro-x86_64 build/architectures/YouTubeMultiScreenPro-arm64 -output "$APP/Contents/MacOS/YouTubeMultiScreenPro"
chmod +x "$APP/Contents/MacOS/YouTubeMultiScreenPro"
lipo -info "$APP/Contents/MacOS/YouTubeMultiScreenPro"
# Validate the actual Mach-O deployment target in both slices (not just Info.plist).
for ARCH in x86_64 arm64; do
  MINOS=$(xcrun vtool -arch "$ARCH" -show-build "$APP/Contents/MacOS/YouTubeMultiScreenPro" | awk '$1 == "minos" {print $2}')
  echo "$ARCH minimum macOS: $MINOS"
  case "$MINOS" in
    11.0|11.0.0|11) ;;
    *) echo "ERROR: $ARCH deployment target must be macOS 11.0"; exit 1 ;;
  esac
done
echo "Built $APP"
if [ "${CI:-}" != "true" ]; then open "$APP"; fi
