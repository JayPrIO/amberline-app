#!/bin/bash
# Release build of one product, printing only errors.   usage: ./build.sh [Groat|groattest]
cd "$(dirname "$0")" || exit 1
if out=$(swift build -c release --product "${1:-Groat}" 2>&1); then exit 0; fi
errors=$(echo "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E '\.swift:[0-9]+:[0-9]+:? .*error' | sed -E 's/.*(Sources\/[^ ]+)/\1/' | sort -u | cut -c1-300 | head -40)
if [ -n "$errors" ] && [ -z "${CI:-}" ]; then echo "$errors"; else echo "$out" | tail -200; fi
exit 1
