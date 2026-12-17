#!/bin/zsh
# Draws the app icon and README header with the app's own dial code:
#   tools/make-artwork.sh
# Writes Resources/AppIcon.icns and docs/header.png.
set -euo pipefail
cd "${0:A:h}/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp tools/make-artwork.swift "$TMP/main.swift"  # top-level code must live in main.swift
swiftc -O -target "$(uname -m)-apple-macos14.0" -import-objc-header Sources/Bridging.h \
  Sources/Dial.swift "$TMP/main.swift" -o "$TMP/make-artwork"
"$TMP/make-artwork" "$PWD"
