#!/bin/zsh
# Vergleicht beide Kerne: vergleich.sh <Test aus Umfang> [KARTO_NAMEN=klein KARTO_RUNDEN=200 KARTO_SAAT=77 KARTO_SELBST=1 …]
# Tests: testBearbeiten testBearbeitenWiderrufen testTexte testPaketeAusgeben testZahlen testReparieren testTempoBearbeiten testAendern testSuchen testZeigen testWiderrufen
wurzel="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$wurzel"
daten="${KARTO_TESTDATEN:-/Users/milanberger/Claude Code/KartoCore/testdaten}"; ordner="$wurzel/build.noindex/sammlungen"
for n in klein mittel gross; do mkdir -p "$ordner/$n"; [ -f "$ordner/$n/collection.anki2" ] || cp -c "$daten/$n.anki2" "$ordner/$n/collection.anki2"; done
t=$1; shift; for v in "$@"; do export "TEST_RUNNER_$v"; done
export TEST_RUNNER_KARTO_SAMMLUNGEN="$ordner"
xcodebuild test-without-building -project Karto.xcodeproj -scheme Karto -configuration Debug -derivedDataPath build.noindex -destination 'platform=macOS,arch=arm64' -only-testing:KartoTests/Umfang/$t 2>&1 | grep -E "UMFANG|ABWEICHUNG|TEMPO|^ +(Anki|Karto):|error: -"
