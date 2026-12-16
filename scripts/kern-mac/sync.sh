#!/bin/zsh
# Zufälliger Sync mit zwei Geräten: sync.sh <Kerne kk|ka|ak|aa> <Abläufe> <Start> [schnell]. a ist Ankis Kern. „schnell“ nur bei kk.
cd "$(dirname "$0")/../.."
export TEST_RUNNER_KARTO_SYNC_KERNE=$1 TEST_RUNNER_KARTO_SYNC_RUNDEN=$2 TEST_RUNNER_KARTO_SYNC_START=$3; [ -n "$4" ] && export TEST_RUNNER_KARTO_SYNC_SCHNELL=1
xcodebuild test-without-building -project Karto.xcodeproj -scheme Karto -configuration Debug -derivedDataPath build.noindex -destination 'platform=macOS,arch=arm64' -only-testing:KartoTests/SyncZufall 2>&1 | grep -E "SYNC|^   |error: -"
