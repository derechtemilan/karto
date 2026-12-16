#!/bin/zsh
# Baut KartoCore nur für macOS, setzt es ins Paket ein und übersetzt die Tests. KARTOCORE zeigt auf den Arbeitsordner des Kerns.
set -e
wurzel="$(cd "$(dirname "$0")/../.." && pwd)"
kern="${KARTOCORE:-/Users/milanberger/Claude Code/KartoCore/.arbeit/mac}"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH" MACOSX_DEPLOYMENT_TARGET=15.0
(cd "$kern" && cargo build --release --lib --locked --target aarch64-apple-darwin 2>&1 | grep -E "^error|Finished" | tail -3)
ziel="$wurzel/Packages/KartoCore/Frameworks/KartoCoreFFI.xcframework/macos-arm64"
cp "$kern/target/aarch64-apple-darwin/release/libkarto_core.a" "$ziel/"; cp "$kern/include/karto_core.h" "$ziel/Headers/KartoCoreFFI/"
cd "$wurzel"; xcodegen generate --quiet
xcodebuild build-for-testing -project Karto.xcodeproj -scheme Karto -configuration Debug -derivedDataPath build.noindex -destination 'platform=macOS,arch=arm64' 2>&1 | grep -E "error:|BUILD" | sort -u
