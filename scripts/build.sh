#!/usr/bin/env bash
# Baut Karto und legt die App in den Programme-Ordner. So gibt es immer nur eine.
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-Release}"
xcodegen generate --quiet
xcodebuild -project Karto.xcodeproj -scheme Karto -configuration "$config" -derivedDataPath build.noindex -destination 'platform=macOS,arch=arm64' build
if pgrep -qf "^/Applications/Karto.app/Contents/MacOS/Karto"; then
  echo "Karto ist offen. Bitte beenden und noch einmal starten, dann wird die neue Version eingesetzt." >&2
  exit 3
fi
rm -rf /Applications/Karto.app
ditto "build.noindex/Build/Products/$config/Karto.app" /Applications/Karto.app
