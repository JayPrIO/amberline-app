#!/bin/bash
# Installs the finished .dmg into a temporary folder and checks that the app really starts.   usage: scripts/smoke.sh dist/Groat-1.0.0.dmg [version]
set -euo pipefail
dmg="${1:?path to the .dmg}"; d="$(mktemp -d)"; app="$d/Fresh Mac/Groat.app"; pid=""
cleanup() { [ -z "$pid" ] || kill "$pid" 2> /dev/null || true; hdiutil detach -quiet "$d/mnt" 2> /dev/null || true; sleep 1; rm -rf "$d"; }
trap cleanup EXIT
mkdir -p "$d/mnt" "$d/home" "$d/Fresh Mac"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$d/mnt" "$dmg"; ditto "$d/mnt/Groat.app" "$app"; hdiutil detach -quiet "$d/mnt"
codesign --verify --deep --strict "$app"; echo "signature ok"
got="$(plutil -extract GroatVersion raw "$app/Contents/Info.plist")"; echo "version $got"
[ -z "${2:-}" ] || [ "$got" = "$2" ] || { echo "expected version $2"; exit 1; }
"$app/Contents/Resources/ai/ollama" --version 2>&1 | grep -i version | tail -1
GROAT_HOME="$d/home" "$app/Contents/MacOS/Groat" > "$d/log" 2>&1 & pid=$!
for _ in $(seq 1 25); do sleep 1; kill -0 "$pid" 2> /dev/null || { echo "The app stopped:"; tail -20 "$d/log"; pid=""; exit 1; }; done
[ -f "$d/home/groat.sqlite" ] || { echo "The app is running but did not start its engines"; exit 1; }
echo "the app starts and keeps running"
