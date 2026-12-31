#!/bin/bash
# Gives everyone a new version of the Mac app. Usage: scripts/release.sh 1.1 ["What is new"]
# It sets the version, builds, signs, has Apple check the app, and puts it on GitHub as the newest release.
# The site always links to the newest release, so the download changes at once, and copies people already have offer to update within a day.
#
# It needs a Developer ID certificate and a notarytool profile in the keychain (see docs/release.md), and gh, signed in.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-}"; news="${2:-}"; plist=scripts/Info.plist; zip=site/public/Suddenly.zip
stop() { echo "$1"; exit 1; }
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || stop 'Which version? For example: scripts/release.sh 1.1 "What is new"'
[ "$(git branch --show-current)" = main ] || stop "Releases are made from main."
git diff --quiet HEAD || stop "Some changes aren't committed yet. Commit them first."
git fetch -q --tags origin main
[ -z "$(git log HEAD..origin/main --oneline)" ] || stop "GitHub has newer commits. Pull them first."
[ -z "$(git tag -l "v$version")" ] || stop "Version $version is out already."
gh auth status >/dev/null 2>&1 || stop "Sign in to GitHub first: gh auth login"
now="$(plutil -extract CFBundleShortVersionString raw "$plist")"
[ "$(printf '%s\n' "$now" "$version" | sort -V | tail -1)" = "$version" ] || stop "$version is older than $now."
export SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}" NOTARY_PROFILE="${NOTARY_PROFILE:-suddenly}"
[ "$SIGN_IDENTITY" ] || stop "There is no Developer ID Application certificate in the keychain."

scripts/test.sh
if [ "$now" != "$version" ]; then
  trap 'git checkout -q -- "$plist"; echo "Nothing was released."' ERR
  build="$(plutil -extract CFBundleVersion raw "$plist")"
  # Not plutil: it would rewrite the whole file.
  sed -i '' -e "/CFBundleShortVersionString/s|<string>.*</string>|<string>$version</string>|" -e "/CFBundleVersion/s|<string>.*</string>|<string>$((build + 1))</string>|" "$plist"
fi
scripts/download.sh
spctl -a -t exec .build/download/Suddenly.app
notes=.build/download/notes.md; appcast=.build/download/appcast.xml
printf '%s\n' "${news:-Suddenly $version for the Mac.}" >"$notes"
scripts/appcast.sh "$zip" "https://github.com/tiagoantunespt/suddenly/releases/download/v$version/" "$notes" "$appcast"
trap - ERR
if [ "$now" != "$version" ]; then git -c user.email="$(git log -1 --format=%ae)" commit -q -m "Suddenly $version" "$plist"; fi
git push -q origin main
gh release create "v$version" "$zip" "$appcast" --target "$(git rev-parse HEAD)" --title "Suddenly $version" --notes-file "$notes"
echo "Suddenly $version is out."
