#!/bin/bash
# Says whether a push needs the Mac job: compile, test and package.   usage: scripts/needs-mac.sh <branch|tag> <name> [commit before the push]
# Text and pictures do not need it. The app, its tests, the scripts and the build workflow do.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"; kind="${1:?branch or tag}"; name="${2:?name}"; before="${3:-}"; here="$(dirname "${BASH_SOURCE[0]}")"
say() { echo "mac=$1"; echo "$2" >&2; exit; }
changed() { ! git diff --quiet "$1" HEAD -- . ':(exclude,glob)*.md' ':(exclude).github/images' ':(exclude).github/dependabot.yml' ':(exclude).github/workflows/codeql.yml'; }
known() { [ -n "$1" ] && git rev-parse -q --verify "$1^{commit}" > /dev/null; }

[ "$kind" = branch ] || say true "A version tag is always built"
case "$name" in
  main | canary | release | release/*)
    [[ "$("${VERSION_SCRIPT:-$here/version.sh}" branch "$name" 2> /dev/null)" != *publish=true* ]] || say true "The app changed since its last version"
    known "$before" || say true "The previous commit is unknown"
    if changed "$before"; then say true "The scripts or the build workflow changed"; fi ;;
  *)
    base="$(git merge-base "${MAIN_REF:-origin/main}" HEAD || true)"; known "$base" || say true "No common commit with main"
    if changed "$base"; then say true "This branch changes the app or how it is built"; fi ;;
esac
say false "Only text or pictures changed, so there is nothing to build"
