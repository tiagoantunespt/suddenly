#!/bin/bash
# Builds the app. Usage: scripts/build-app.sh [release|debug]
#   release  build/Suddenly.app, the one to use
#   debug    build/debug/Suddenly.app, which can rehearse itself (see rehearse.sh) and keeps its own settings
# UNIVERSAL=1 builds for Intel Macs as well, which takes about twice as long.
# INTO=folder puts it somewhere other than build/.
# SERVER is where accounts and personal pages live: https://trysuddenly.com in a release, http://localhost:5400 in a debug build (see server/README.md).
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
app="${INTO:-$PWD/build}/Suddenly.app"
[ "$config" = debug ] && app="${INTO:-$PWD/build}/debug/Suddenly.app"
if pgrep -f "^$app/Contents/MacOS/Suddenly" >/dev/null; then echo "$app is open. Quit it first, then run this again."; exit 1; fi
flags=(-c "$config")
[ "${UNIVERSAL:-}" ] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}" --product Suddenly
swift build "${flags[@]}" --product suddenly-cli
bin="$(swift build "${flags[@]}" --show-bin-path)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp "$bin/Suddenly" "$app/Contents/MacOS/"
# The command line and agents use this one. It can't sit beside the app: most disks see "Suddenly" and "suddenly" as the same name.
cp "$bin/suddenly-cli" "$app/Contents/Helpers/suddenly"
cp -R "$bin/Suddenly_ComicCore.bundle" "$app/Contents/Resources/"
# Sparkle, which installs updates. Its XPC services are only for sandboxed apps.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
cp -R .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
cp scripts/Info.plist "$app/Contents/Info.plist"
[ -f Assets/AppIcon.icns ] && cp Assets/AppIcon.icns "$app/Contents/Resources/"
printf 'APPL????' > "$app/Contents/PkgInfo"
if [ "$config" = debug ]; then
  plutil -replace CFBundleIdentifier -string app.suddenly.Suddenly.debug "$app/Contents/Info.plist"
  # Comics and suddenly:// links are for the real one.
  plutil -replace CFBundleDocumentTypes.0.LSHandlerRank -string None "$app/Contents/Info.plist"
  plutil -remove CFBundleURLTypes "$app/Contents/Info.plist"
fi
[ "$config" = debug ] || SERVER="${SERVER:-https://trysuddenly.com}"
[ -z "${SERVER:-}" ] || plutil -replace SuddenlyServer -string "$SERVER" "$app/Contents/Info.plist"
# Signed for this Mac only, unless SIGN_IDENTITY names a Developer ID. Apple notarizes only what has the hardened runtime and a timestamp.
sign=(--force --sign "${SIGN_IDENTITY:--}")
[ "${SIGN_IDENTITY:-}" ] && sign+=(--options runtime --timestamp)
for part in Versions/B/Autoupdate Versions/B/Updater.app ""; do codesign "${sign[@]}" "$sparkle/$part"; done
codesign "${sign[@]}" --identifier app.suddenly.helper "$app/Contents/Helpers/suddenly"
codesign "${sign[@]}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
