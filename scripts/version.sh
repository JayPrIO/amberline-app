#!/bin/bash
# Works out what a push should be called.   usage: scripts/version.sh <branch|tag> <name>
#
#   tag 1.2.3 on main      1.2.3             stable
#   main                   1.2.3-beta.N
#   release, release/*     1.2.3-release.N
#   canary                 1.2.3-canary.N
#   anything else          no build
#
# A branch also gets no build if only the README, .github or scripts changed since its last version.
#
# 1.2.3 is the next version: the VERSION file, or one patch above the newest stable tag if that is not lower.
# N counts up from the tags that already exist.
set -euo pipefail
kind="${1:?branch or tag}"; name="${2:?name}"
stable='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
out() { printf 'publish=%s\nversion=%s\nbase=%s\nchannel=%s\nprevious=%s\n' "$1" "$2" "$3" "$4" "$5"; }
newest() { git tag --list | grep -E "$stable" | grep -vxF "${1:-none}" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1; }

if [ "$kind" = tag ]; then
  [[ "$name" =~ $stable ]] || { echo "Not a release tag: $name (expected something like 1.2.3)" >&2; exit 1; }
  git merge-base --is-ancestor "$name^{commit}" "${MAIN_REF:-origin/main}" || { echo "Tag $name is not on main, so it will not be released" >&2; exit 1; }
  out true "$name" "$name" stable "$(newest "$name" || true)"; exit
fi
case "$name" in main) channel=beta ;; release | release/*) channel=release ;; canary) channel=canary ;; *) out false "" "" "" ""; exit ;; esac
base="$(tr -d '[:space:]' < VERSION)"; [[ "$base" =~ $stable ]] || { echo "VERSION must look like 1.2.3, not '$base'" >&2; exit 1; }
last="$(newest || true)"
if [ -n "$last" ] && [ "$(printf '%s\n%s\n' "$base" "$last" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$last" ]; then base="${last%.*}.$((${last##*.} + 1))"; fi
prefix="$base-$channel."
n="$(git tag --list "$prefix*" | awk -v p="$prefix" 'index($0, p) == 1 { r = substr($0, length(p) + 1); if (r ~ /^[0-9]+$/ && r + 0 > m) m = r + 0 } END { print m + 0 }')"
prev=""; [ "$n" -gt 0 ] && prev="$prefix$n"
prev="${prev:-$last}"; publish=true
if [ -n "$prev" ] && git diff --quiet "$prev" HEAD -- . ':(exclude,glob)*.md' ':(exclude).github' ':(exclude)scripts'; then publish=false; echo "Nothing in the app changed since $prev, so there is no new version" >&2; fi
out $publish "$prefix$((n + 1))" "$base" "$channel" "$prev"
