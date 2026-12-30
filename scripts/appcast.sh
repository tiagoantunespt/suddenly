#!/bin/bash
# Makes the file in which copies of the app see that there is a new version. Usage: scripts/appcast.sh <Suddenly.zip> <address of the folder it will be in> <notes.md> <appcast.xml>
# It is signed with a key in the keychain, "Private key for signing Sparkle updates", account "suddenly". Copies of the app install nothing without that signature.
set -euo pipefail
cd "$(dirname "$0")/.."
box="$(mktemp -d)"; trap 'rm -rf "$box"' EXIT
cp "$1" "$box/Suddenly.zip"; cp "$3" "$box/Suddenly.md"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account suddenly --embed-release-notes --download-url-prefix "$2" --link https://trysuddenly.com -o "$box/appcast.xml" "$box"
grep -q edSignature "$box/appcast.xml" || { echo "The update isn't signed."; exit 1; }
cp "$box/appcast.xml" "$4"
