#!/usr/bin/env bash
# Baut Karto zum Weitergeben: Release, mit Developer ID signiert, von Apple notarisiert, als DMG.
# Ergebnis: build.noindex/release/Karto.dmg. Öffnet sich auf jedem Mac ohne Warnung.
#
# Einmalig vorher:
#   1. Zertifikat „Developer ID Application“ im Schlüsselbund.
#   2. Zugang zum Notardienst speichern (fragt nach einem App-spezifischen Passwort):
#      xcrun notarytool store-credentials karto-notar --apple-id DEINE-APPLE-ID --team-id 863NFUR6J9
set -euo pipefail
cd "$(dirname "$0")/.."

team=863NFUR6J9
identity="Developer ID Application: Milan Berger ($team)"
profile="${NOTARY_PROFILE:-karto-notar}"
out=build.noindex/release

security find-identity -v -p codesigning | grep -q "$identity" || { echo "Zertifikat „$identity“ fehlt im Schlüsselbund." >&2; exit 1; }

xcodegen generate --quiet
xcodebuild -project Karto.xcodeproj -scheme Karto -configuration Release -derivedDataPath build.noindex \
  -destination 'generic/platform=macOS' \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$team" \
  ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build > build.noindex/release.log 2>&1 || { grep -E "error:" build.noindex/release.log >&2; echo "Bauen fehlgeschlagen, siehe build.noindex/release.log" >&2; exit 1; }

app=build.noindex/Build/Products/Release/Karto.app
codesign --verify --deep --strict "$app"
# Die Debugger-Berechtigung, die Xcode sonst einbaut, lehnt Apple ab.
if codesign -d --entitlements - "$app" 2>/dev/null | grep -q get-task-allow; then echo "get-task-allow ist noch gesetzt." >&2; exit 1; fi

# DMG mit Verknüpfung zu Programme, zum Hineinziehen.
rm -rf "$out"; mkdir -p "$out/dmg"
ditto "$app" "$out/dmg/Karto.app"
ln -s /Applications "$out/dmg/Programme"
hdiutil create -quiet -volname Karto -srcfolder "$out/dmg" -ov -format UDZO "$out/Karto.dmg"
rm -rf "$out/dmg"
codesign --sign "$identity" --timestamp "$out/Karto.dmg"

if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
  echo "Signiert, aber nicht notarisiert: Zugang „$profile“ fehlt (siehe oben im Skript)." >&2
  exit 2
fi
xcrun notarytool submit "$out/Karto.dmg" --keychain-profile "$profile" --wait --output-format plist > "$out/notar.plist"
id=$(plutil -extract id raw "$out/notar.plist"); status=$(plutil -extract status raw "$out/notar.plist")
echo "Apple: $status"
if [[ "$status" != Accepted ]]; then xcrun notarytool log "$id" --keychain-profile "$profile" >&2; exit 1; fi
xcrun stapler staple "$out/Karto.dmg"
spctl --assess --type open --context context:primary-signature --verbose "$out/Karto.dmg"
echo "Fertig: $out/Karto.dmg"
