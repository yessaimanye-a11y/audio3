#!/bin/bash
# Runs on GitHub's macOS runner (see .github/workflows/build.yml). You do not run this yourself.
set -euo pipefail

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf build
APP="build/AudioController.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AudioController" "$APP/Contents/MacOS/AudioController"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Sign with a fixed self-signed identity (Resources/signing.p12). Because the identity is the same on every
# build, macOS keeps the Accessibility / Input Monitoring permission across updates.
SIGNED=0
if [ -f Resources/signing.p12 ]; then
  KC="${RUNNER_TEMP:-/tmp}/ac-build.keychain-db"
  security create-keychain -p ci "$KC"
  security set-keychain-settings -lut 3600 "$KC"
  security unlock-keychain -p ci "$KC"
  security import Resources/signing.p12 -k "$KC" -P audiocontroller -A -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k ci "$KC" >/dev/null 2>&1 || true
  security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
  if codesign --force --deep --sign "Audio Controller Local" --keychain "$KC" "$APP"; then SIGNED=1; fi
fi
if [ "$SIGNED" = "0" ]; then
  echo "WARNING: stable signing failed, falling back to ad-hoc (permissions will reset on each update)"
  codesign --force --deep --sign - "$APP"
fi
codesign -dv "$APP" 2>&1 | grep -i "identifier\|authority\|signature" || true
codesign -d -r- "$APP" 2>&1 | tail -2 || true

mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Audio Controller" -srcfolder build/dmg -ov -format UDZO build/AudioController.dmg
lipo -info "$APP/Contents/MacOS/AudioController" || true
ls -la build
