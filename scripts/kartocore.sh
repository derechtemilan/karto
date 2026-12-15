#!/usr/bin/env bash
# Baut Kartos eigenen Lernkern aus dem Nachbarordner KartoCore und kopiert ihn ins Package.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CORE="${KARTOCORE:-$ROOT/../KartoCore}"
"$CORE/scripts/build-xcframework.sh"
mkdir -p "$ROOT/Packages/KartoCore/Frameworks"
rm -rf "$ROOT/Packages/KartoCore/Frameworks/KartoCoreFFI.xcframework"
cp -R "$CORE/out/KartoCoreFFI.xcframework" "$ROOT/Packages/KartoCore/Frameworks/"
