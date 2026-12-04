#!/bin/zsh
# Builds Sada.app without an Xcode project. Usage: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Sada.app
VERSION=$(tr -d ' \n' < VERSION)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)

swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Sada

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Sada"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Sada</string>
  <key>CFBundleDisplayName</key><string>Sada</string>
  <key>CFBundleIdentifier</key><string>com.hassan.sada</string>
  <key>CFBundleExecutable</key><string>Sada</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSMicrophoneUsageDescription</key><string>Sada needs the microphone so you can hear your voice with echo and reverb.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

# Sign with the "Sada Release" certificate (a self-signed one that lives only in the release
# Mac's Keychain). Every build and every update then has the same identity, so macOS keeps
# the mic permission across updates. Without it (any other Mac), sign ad-hoc.
IDENTITY=$(security find-identity -p codesigning | awk '/"Sada Release"/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
SIGNER="ad-hoc"; [[ -n "$IDENTITY" ]] && SIGNER="Sada Release"
echo "Built $APP ($VERSION, build $BUILD) signed by $SIGNER"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Sada 2>/dev/null || true
  rm -rf /Applications/Sada.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Sada.app"
fi
