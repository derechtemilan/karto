#!/usr/bin/env bash
# Packt eine fertige App in eine DMG mit gestaltetem Installationsfenster.
# Aufruf: scripts/make-dmg.sh <Karto.app> <Karto.dmg>
# Das Fenster richtet der Finder ein. Beim ersten Mal fragt macOS, ob das Terminal ihn steuern darf.
set -euo pipefail
app="$1"; dmg="$2"
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
mount=""
cleanup() { [[ -n "$mount" ]] && hdiutil detach -quiet -force "$mount" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT

swift "$here/make-dmg-background.swift" "$work"
mkdir -p "$work/inhalt/.background"
tiffutil -cathidpicheck "$work/hintergrund.png" "$work/hintergrund@2x.png" -out "$work/inhalt/.background/hintergrund.tiff" >/dev/null 2>&1
ditto "$app" "$work/inhalt/Karto.app"
ln -s /Applications "$work/inhalt/Programme"

hdiutil create -quiet -volname Karto -srcfolder "$work/inhalt" -fs HFS+ -format UDRW -ov "$work/roh.dmg"
# Der Name im Finder kann „Karto 1“ heißen, wenn schon eine Karto-DMG offen ist.
mount="$(hdiutil attach -readwrite -noverify -noautoopen "$work/roh.dmg" | grep -o '/Volumes/.*' | tail -1)"
volume="$(basename "$mount")"

osascript - "$volume" <<'APPLE' >/dev/null
on run argv
  tell application "Finder"
    tell disk (item 1 of argv)
      open
      set w to container window
      set current view of w to icon view
      set toolbar visible of w to false
      set statusbar visible of w to false
      set pathbar visible of w to false
      set bounds of w to {240, 160, 840, 572}
      set o to icon view options of w
      set arrangement of o to not arranged
      set icon size of o to 128
      set text size of o to 13
      set background picture of o to file ".background:hintergrund.tiff"
      set position of item "Karto.app" of w to {160, 175}
      set position of item "Programme" of w to {440, 175}
      update without registering applications
      delay 1
      close
    end tell
  end tell
end run
APPLE

# Der Finder schreibt das Layout verzögert.
for _ in {1..20}; do [[ -s "$mount/.DS_Store" ]] && break; sleep 0.5; done
[[ -s "$mount/.DS_Store" ]] || { echo "Der Finder hat das Fensterlayout nicht gespeichert." >&2; exit 1; }
sync; sleep 1
rm -rf "$mount/.fseventsd" "$mount/.Trashes"
for _ in {1..10}; do hdiutil detach -quiet "$mount" && { mount=""; break; }; sleep 1; done
[[ -z "$mount" ]] || { echo "Das Abbild lässt sich nicht auswerfen." >&2; exit 1; }

rm -f "$dmg"
hdiutil convert -quiet "$work/roh.dmg" -format UDZO -imagekey zlib-level=9 -o "$dmg"
