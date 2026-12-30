#!/bin/bash
# Makes site/public/Suddenly.zip, the download on the landing page: the release app for Apple silicon and Intel Macs.
# It builds in a folder of its own, so a copy that is open stays as it is.
#
# For other people's Macs it also needs:
#   SERVER=https://…                       where accounts and pages live
#   SIGN_IDENTITY="Developer ID Application: …"   from an Apple Developer account
#   NOTARY_PROFILE=name                    made once with: xcrun notarytool store-credentials name
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/download"; app="$out/Suddenly.app"; zip="site/public/Suddenly.zip"
mkdir -p "$out"
UNIVERSAL=1 INTO="$out" scripts/build-app.sh release
for file in MacOS/Suddenly Helpers/suddenly; do
  for kind in arm64 x86_64; do lipo "$app/Contents/$file" -verify_arch "$kind" || { echo "$file doesn't run on $kind."; exit 1; }; done
done
pack() { rm -f "$zip"; ditto -c -k --keepParent "$app" "$zip"; }
pack
if [ "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"; pack
elif [ -z "${SIGN_IDENTITY:-}" ]; then echo "Signed for this Mac only: on others, macOS will refuse to open it."; fi
echo "Made $zip, $(($(stat -f %z "$zip") / 1000000)) MB"
