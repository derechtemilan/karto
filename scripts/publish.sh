#!/usr/bin/env bash
# Veröffentlicht eine neue Version. Alle installierten Kartos finden sie dann über „Nach Updates suchen“.
# Aufruf: scripts/publish.sh 1.1 "- Was neu ist
# - Noch etwas"
# Braucht die Einrichtung aus scripts/release.sh und eine Anmeldung bei `gh`.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-}"; notes="${2:-}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ && -n "$notes" ]] || { echo 'Aufruf: scripts/publish.sh 1.1 "- Was neu ist"' >&2; exit 1; }
repo=derechtemilan/karto
branch="$(git branch --show-current)"

git diff --quiet HEAD || { echo "Es gibt Änderungen, die noch nicht committet sind." >&2; exit 1; }
git fetch -q origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$branch")" ]] || { echo "$branch ist nicht auf dem Stand von GitHub." >&2; exit 1; }
if gh release view "v$version" -R "$repo" >/dev/null 2>&1; then echo "Version $version gibt es schon." >&2; exit 1; fi
latest="$(gh release list -R "$repo" --exclude-drafts --exclude-pre-releases --limit 1 --json tagName -q '.[0].tagName')"; latest="${latest#v}"
if [[ -n "$latest" && "$(printf '%s\n' "$latest" "$version" | sort -V | tail -1)" != "$version" ]]; then echo "Version $version ist älter als $latest." >&2; exit 1; fi

# Klappt das Bauen nicht, bleibt die alte Versionsnummer stehen.
restore() { git checkout -q -- project.yml; }
trap restore EXIT
sed -i '' -E "s/^( *MARKETING_VERSION: ).*/\1\"$version\"/" project.yml
./scripts/release.sh
built="$(plutil -extract CFBundleShortVersionString raw build.noindex/Build/Products/Release/Karto.app/Contents/Info.plist)"
[[ "$built" == "$version" ]] || { echo "Gebaut wurde $built statt $version." >&2; exit 1; }

if ! git diff --quiet -- project.yml; then git commit -q -m "Version $version" -- project.yml; fi
trap - EXIT
git push -q origin "$branch"
gh release create "v$version" build.noindex/release/Karto.dmg -R "$repo" --target "$(git rev-parse HEAD)" --title "Karto $version" --notes "$notes" --latest
