#!/bin/bash
# Fast path while developing: puts a fresh build into the packaged app.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh Groat
cp .build/release/Groat dist/Groat.app/Contents/MacOS/
codesign -f -s - --entitlements Packaging/entitlements.plist dist/Groat.app 2> /dev/null
echo built
