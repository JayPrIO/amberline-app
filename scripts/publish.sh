#!/bin/bash
# Publishes dist/Groat-$VERSION.dmg to GitHub Releases. Runs in the pipeline.
set -euo pipefail
: "${VERSION:?}" "${CHANNEL:?}" "${GITHUB_SHA:?}" "${GITHUB_REPOSITORY:?}"
dmg="dist/Groat-$VERSION.dmg"; notes="$(mktemp)"
case "$CHANNEL" in
  stable) about="Stable version." ;;
  beta) about="Beta: the latest from main. Newer and less tested than a stable version." ;;
  release) about="Release candidate for the next stable version." ;;
  canary) about="Canary: an early, experimental build. Expect problems." ;;
  *) echo "Unknown channel $CHANNEL"; exit 1 ;;
esac
cat > "$notes" <<TEXT
$about

**Install:** open \`$(basename "$dmg")\` and drag Groat to Applications. macOS will probably block the first launch, because the app is not registered with Apple: open System Settings, Privacy & Security, and click Open Anyway.

Needs an Apple Silicon Mac with macOS 15 or later. It cannot place real orders, and nothing in it is financial advice.

SHA-256: \`$(cut -d' ' -f1 "$dmg.sha256")\`
TEXT
opts=(--title "Groat $VERSION" --notes-file "$notes" --generate-notes)
[ -z "${PREVIOUS:-}" ] || opts+=(--notes-start-tag "$PREVIOUS")
if [ "$CHANNEL" = stable ]; then opts+=(--verify-tag --latest); else opts+=(--target "$GITHUB_SHA" --prerelease --latest=false); fi
gh release create "$VERSION" "$dmg" "$dmg.sha256" --repo "$GITHUB_REPOSITORY" "${opts[@]}"
