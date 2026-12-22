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
#   NOTARY_KEY         path to an App Store Connect API key (.p8). With "release" and a
#                      Developer ID identity, notarizes and staples the app and disk image
#   NOTARY_KEY_ID      that key's ID
#   NOTARY_ISSUER_ID   the issuer ID shown above the keys in App Store Connect
#   DIAGNOSTICS=1      include the SCARLETT_STRESS stress-test mode
set -euo pipefail
cd "${0:A:h}"

VERSION="${VERSION:-1.0.0}"
IDENTITY="${CODESIGN_IDENTITY:--}"
MIN_MACOS=14.0
APP="build/Scarlett Volume.app"
SOURCES=(Sources/main.swift Sources/App.swift Sources/Scarlett.swift Sources/VolumeHUD.swift Sources/Dial.swift Sources/KeyInterceptor.swift Sources/Trace.swift Sources/VolumeMenuView.swift Sources/UpdateChecker.swift)

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

if [[ -n "${NOTARY_KEY:-}" ]]; then
  : "${NOTARY_KEY_ID:?is required with NOTARY_KEY}" "${NOTARY_ISSUER_ID:?is required with NOTARY_KEY}"
  [[ "$IDENTITY" != "-" ]] || { echo "Notarizing needs a Developer ID in CODESIGN_IDENTITY" >&2; exit 1; }
fi

# Sends a .zip or .dmg to Apple's notary service and waits for the verdict.
notarize() {
  local auth=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
  local result=build/notary-result.plist result_status
  echo "Notarizing $1…"
  xcrun notarytool submit "$1" "${auth[@]}" --wait --timeout 30m --output-format plist > "$result" \
    || { cat "$result" >&2; return 1; }
  result_status="$(plutil -extract status raw "$result")"
  if [[ "$result_status" != Accepted ]]; then
    echo "Notarization of $1 failed: $result_status" >&2
    xcrun notarytool log "$(plutil -extract id raw "$result")" "${auth[@]}" >&2 || true
    return 1
  fi
}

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

KEYCHAIN_ARGS=()
[[ -n "${CODESIGN_KEYCHAIN:-}" ]] && KEYCHAIN_ARGS=(--keychain "$CODESIGN_KEYCHAIN")
if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" "$APP"
fi
echo "Built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/ScarlettVolume"))"

if [[ "${1:-}" == "release" ]]; then
  # Notarize the app itself first, so that both downloads contain a stapled copy that
  # opens without an internet connection.
  if [[ -n "${NOTARY_KEY:-}" ]]; then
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
  if [[ -n "${NOTARY_KEY:-}" ]]; then
    codesign --force --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" build/Scarlett-Volume.dmg
    notarize build/Scarlett-Volume.dmg
    xcrun stapler staple build/Scarlett-Volume.dmg
  fi
  echo "Packed build/Scarlett-Volume.dmg and build/Scarlett-Volume.zip"
fi
