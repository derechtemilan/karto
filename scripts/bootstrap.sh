#!/usr/bin/env bash
# Baut Ankis Kern für Mac und iPhone und kopiert ihn samt generiertem Swift-Code ins Package AnkiCore.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=15.0 IPHONEOS_DEPLOYMENT_TARGET=18.0
OUT="$ROOT/vendor/anki/out/ankicore-apple"
PKG="$ROOT/Packages/AnkiCore"

if [[ "${1:-}" != "--copy-only" ]]; then
    git -C "$ROOT" submodule update --init vendor/anki
    git -C "$ROOT/vendor/anki" submodule update --init --depth 1 ftl/core-repo ftl/qt-repo
    cd "$ROOT/vendor/anki"   # Hier gilt die Rust-Version aus rust-toolchain.toml.
    rustup target add aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
    ./ankicore-ffi/scripts/build-xcframework.sh
fi

rm -rf "$PKG/Frameworks/AnkiCoreFFI.xcframework" "$PKG/Sources/AnkiCore/Generated"
mkdir -p "$PKG/Frameworks" "$PKG/Sources/AnkiCore/Generated"
cp -R "$OUT/AnkiCoreFFI.xcframework" "$PKG/Frameworks/"
cp "$OUT"/Swift/Protos/anki/*.pb.swift "$OUT"/Swift/AnkiCore/*.swift "$PKG/Sources/AnkiCore/Generated/"
(cd "$ROOT" && xcodegen generate --quiet)
echo "Fertig. Karto.xcodeproj kann geöffnet werden."
