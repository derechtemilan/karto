#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
xcodebuild -project Karto.xcodeproj -scheme Karto -configuration "${1:-Debug}" -derivedDataPath build -destination 'platform=macOS,arch=arm64' build
