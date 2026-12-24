#!/bin/bash
# Fetches and builds the two bundled helpers into build/. Needed once, or to update them. Uses about 3 GB while it runs; pass --clean to remove the downloads after.
set -euo pipefail
cd "$(dirname "$0")/.."; W=build/work; mkdir -p $W build/ai
OLLAMA=v0.40.25; OLLAMA_SHA=156f23311c9c6fe4c103f9f8dcbb9333856993d670991ab77205cfe23eadd988; LEAN=1b11d7287ad0c0f46cbe6b06ec614e6c40714d4e
DOTNET=10.0.405; DOTNET_SHA=4930fde3d05c805ea811953d18fdad639dc5b06d865a24a5cbfa19552ec136b5cd30795d73c9cac5df4ec7e3f8c9236df154d2edb3ee3adbee0156f674cf4543
echo "AI engine: Ollama $OLLAMA"
curl -fL# https://github.com/ollama/ollama/releases/download/$OLLAMA/ollama-darwin.tgz -o $W/ollama.tgz; echo "$OLLAMA_SHA  $W/ollama.tgz" | shasum -a 256 -c -
rm -rf $W/ollama build/ai; mkdir -p $W/ollama build/ai; tar -xzf $W/ollama.tgz -C $W/ollama
thin() { if [ "$(lipo -archs "$1" | wc -w)" -gt 1 ]; then lipo "$1" -thin arm64 -output "$2"; else cp "$1" "$2"; fi; }
for f in ollama llama-server; do thin $W/ollama/$f build/ai/$f; chmod +x build/ai/$f; done
for d in mlx_metal_v3 mlx_metal_v4; do mkdir -p build/ai/$d; for f in "$W/ollama/$d"/*; do case $f in *.dylib) thin "$f" "build/ai/$d/$(basename "$f")";; *) cp "$f" build/ai/$d/;; esac; done; done
# PathMap keeps the builder's own folder names out of the files.
echo "Backtest engine: QuantConnect LEAN $LEAN"
export DOTNET_ROOT="$PWD/$W/dotnet" DOTNET_CLI_HOME="$PWD/$W/home" NUGET_PACKAGES="$PWD/$W/nuget" DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
if [ ! -x $W/dotnet/dotnet ]; then
  curl -fL# https://builds.dotnet.microsoft.com/dotnet/Sdk/$DOTNET/dotnet-sdk-$DOTNET-osx-arm64.tar.gz -o $W/dotnet.tgz; echo "$DOTNET_SHA  $W/dotnet.tgz" | shasum -a 512 -c -
  mkdir -p $W/dotnet; tar -xzf $W/dotnet.tgz -C $W/dotnet; rm $W/dotnet.tgz
fi
if [ ! -d $W/Lean ]; then git init -q $W/Lean; git -C $W/Lean fetch -q --depth 1 https://github.com/QuantConnect/Lean $LEAN; git -C $W/Lean checkout -q FETCH_HEAD; fi
$W/dotnet/dotnet publish Engine -c Release -o build/engine -v q --nologo --disable-build-servers -p:LeanDir="$PWD/$W/Lean" -p:PathMap="$PWD=/src" | grep -E ' error ' || true
python3 Packaging/licences.py --check
[ -x build/engine/groat-engine ] && echo "Both helpers are ready."
[ "${1:-}" = --clean ] && rm -rf $W || true
