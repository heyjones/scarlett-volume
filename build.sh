#!/bin/zsh
# Builds a universal "Scarlett Volume.app" into ./build.
#
#   ./build.sh            build the app
#   ./build.sh release    also make build/Scarlett-Volume.dmg and .zip for a release
#
# Environment:
#   VERSION            version string (default: 1.0.0)
#   CODESIGN_IDENTITY  signing identity: name or SHA-1 hash (default: "-", ad-hoc)
#   CODESIGN_KEYCHAIN  keychain holding that identity (default: the search list)
#   NOTARY_PROFILE     notarytool credentials profile; notarizes a release build
#                      (needs a Developer ID Application identity). It is looked
#                      up in CODESIGN_KEYCHAIN if that is set.
#   DIAGNOSTICS=1      include the SCARLETT_STRESS stress-test mode
set -euo pipefail
cd "${0:A:h}"

VERSION="${VERSION:-1.0.0}"
IDENTITY="${CODESIGN_IDENTITY:--}"
MIN_MACOS=14.0
KEYCHAIN_ARGS=()
[[ -n "${CODESIGN_KEYCHAIN:-}" ]] && KEYCHAIN_ARGS=(--keychain "$CODESIGN_KEYCHAIN")
if [[ -n "${NOTARY_PROFILE:-}" && "$IDENTITY" == "-" ]]; then
  echo "NOTARY_PROFILE needs CODESIGN_IDENTITY set to a Developer ID Application certificate" >&2
  exit 1
fi
APP="build/Scarlett Volume.app"
SOURCES=(Sources/main.swift Sources/App.swift Sources/Scarlett.swift Sources/VolumeHUD.swift Sources/Dial.swift Sources/KeyInterceptor.swift Sources/Trace.swift Sources/VolumeMenuView.swift Sources/UpdateChecker.swift)

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

SWIFT_FLAGS=()
[[ "${DIAGNOSTICS:-}" == 1 ]] && SWIFT_FLAGS+=(-D DIAGNOSTICS)

for arch in arm64 x86_64; do
  target="$arch-apple-macos$MIN_MACOS"
  clang -c -O2 -Wall -target "$target" -o "build/fcp-$arch.o" Sources/fcp.c
  swiftc -O -target "$target" "${SWIFT_FLAGS[@]}" -import-objc-header Sources/Bridging.h \
    "${SOURCES[@]}" "build/fcp-$arch.o" \
    -framework IOKit -framework CoreAudio -framework ServiceManagement -lz \
    -o "build/ScarlettVolume-$arch"
done
lipo -create -output "$APP/Contents/MacOS/ScarlettVolume" build/ScarlettVolume-arm64 build/ScarlettVolume-x86_64

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.heyjones.scarlett-volume</string>
  <key>CFBundleName</key><string>Scarlett Volume</string>
  <key>CFBundleDisplayName</key><string>Scarlett Volume</string>
  <key>CFBundleExecutable</key><string>ScarlettVolume</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0-or-later</string>
</dict></plist>
PLIST

if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" "$APP"
fi
echo "Built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/ScarlettVolume"))"

# Sends a .zip or .dmg to Apple and waits for the verdict. notarytool can exit 0 for
# a rejected upload, so check the status itself, and show Apple's log if it failed.
notarize() {
  local result id
  echo "Notarizing $1..."
  result="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" "${KEYCHAIN_ARGS[@]}" --wait 2>&1)" || true
  echo "$result"
  if ! grep -q "status: Accepted" <<< "$result"; then
    id="$(awk '$1 == "id:" {print $2; exit}' <<< "$result")"
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" "${KEYCHAIN_ARGS[@]}" || true
    echo "Notarization of $1 failed" >&2
    return 1
  fi
}

if [[ "${1:-}" == "release" ]]; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    # Staple the app before packing it, so its first launch works offline too.
    ditto -c -k --keepParent "$APP" build/notarize.zip
    notarize build/notarize.zip
    rm build/notarize.zip
    xcrun stapler staple "$APP"
  fi
  ditto -c -k --keepParent "$APP" build/Scarlett-Volume.zip
  # Disk image that opens to the app next to an Applications shortcut, for drag-to-install.
  STAGE=build/dmg
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -quiet -volname "Scarlett Volume" -srcfolder "$STAGE" -ov -format UDZO build/Scarlett-Volume.dmg
  rm -rf "$STAGE"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    codesign --force --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" build/Scarlett-Volume.dmg
    notarize build/Scarlett-Volume.dmg
    xcrun stapler staple build/Scarlett-Volume.dmg
  fi
  echo "Packed build/Scarlett-Volume.dmg and build/Scarlett-Volume.zip"
fi
