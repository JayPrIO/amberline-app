#!/bin/bash
# Builds dist/Groat.app and dist/Groat-<version>.dmg.   usage: ./package.sh [app]   ("app" skips the .dmg)
#
# APP_VERSION    shown in the app and the file name; defaults to the VERSION file plus "-dev"
# BUILD_NUMBER   defaults to 0
# SIGN_ID        "Developer ID Application: ..." to share without security warnings; by default it signs for local use only
# NOTARY_PROFILE a profile made with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")"
trap 'echo "package.sh stopped at line $LINENO: $BASH_COMMAND" >&2' ERR
# Runs a command and shows what it said only if it failed.
quietly() { local said; said="$("$@" 2>&1)" || { echo "$said" >&2; return 1; }; }
version="${APP_VERSION:-$(tr -d '[:space:]' < VERSION)-dev}"; id="${SIGN_ID:--}"
app=dist/Groat.app; res="$app/Contents/Resources"; plist="$app/Contents/Info.plist"
[ -x build/ai/ollama ] && [ -x build/engine/groat-engine ] || { echo "Missing helpers: run Packaging/helpers.sh first"; exit 1; }
./build.sh Groat

rm -rf dist; mkdir -p "$app/Contents/MacOS" "$res/Licenses"
cp .build/release/Groat "$app/Contents/MacOS/"; quietly strip -x "$app/Contents/MacOS/Groat"
cp Packaging/Info.plist "$plist"
plutil -replace CFBundleShortVersionString -string "${version%%-*}" "$plist"
plutil -replace CFBundleVersion -string "${BUILD_NUMBER:-0}" "$plist"
plutil -replace GroatVersion -string "$version" "$plist"
cp -R Resources/* "$res/"; cp LICENSE "$res/Licenses/Groat.txt"; cp Licenses/* "$res/Licenses/"; ditto build/engine "$res/engine"; ditto build/ai "$res/ai"
find "$res/engine" \( -name '*.xml' -o -name '*.pdb' -o -name '*.py' -o -name createdump \) -delete
if [ ! -f build/AppIcon.icns ]; then swift Packaging/icon.swift build/AppIcon.iconset; iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns; fi
cp build/AppIcon.icns "$res/"

# Never ship the builder's own folder names. Ollama's files carry its makers' paths, so only the project path is checked there.
if grep -rlaF "$PWD" "$app" || { [ -z "${CI:-}" ] && grep -rlaF --exclude-dir=ai "$HOME" "$app"; }; then echo "Stopped: the files above contain a path from this computer"; exit 1; fi

opts=(--force --sign "$id" --entitlements Packaging/entitlements.plist); [ "$id" = - ] || opts+=(--options runtime --timestamp)
xattr -cr "$app"; signed=0
while IFS= read -r -d '' f; do
  # Old signatures go first: macOS 26 refuses to replace the one on .NET's libclrgc, whose two timestamps disagree.
  if [[ "$(file -b "$f")" == *Mach-O* ]]; then codesign --remove-signature "$f" 2> /dev/null || true; quietly codesign "${opts[@]}" "$f"; signed=$((signed + 1)); fi
done < <(find "$res" -type f \( -name '*.dylib' -o -name '*.so' -o -perm +111 \) -print0)
quietly codesign "${opts[@]}" "$app"; codesign --verify --deep --strict "$app"; echo "Groat $version: signed the app and $signed bundled files"
[ "${1:-}" != app ] || exit 0

dmg="dist/Groat-$version.dmg"; stage=dist/stage; mkdir "$stage"
ditto "$app" "$stage/Groat.app"; ln -s /Applications "$stage/Applications"; cp Packaging/ReadMe.txt "$stage/Read me first.txt"
for try in 1 2 3; do hdiutil create -quiet -volname Groat -srcfolder "$stage" -fs APFS -format ULFO -ov "$dmg" && break; [ $try -lt 3 ] || exit 1; sleep 5; done      # sometimes "busy" on build machines
rm -rf "$stage"
if [ "$id" != - ]; then
  codesign --force --sign "$id" --timestamp "$dmg"
  if [ -n "${NOTARY_PROFILE:-}" ]; then xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait; xcrun stapler staple "$dmg"; fi
fi
(cd dist && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256"); cat "$dmg.sha256"; du -h "$dmg"
