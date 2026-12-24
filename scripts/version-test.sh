#!/bin/bash
# Checks the version rules in a throwaway repository.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT; cd "$d"; bad=0
git init -q -b main; git config user.name t; git config user.email t@example.invalid; git config commit.gpgsign false; git config tag.gpgsign false
export MAIN_REF=main; echo 1.0.0 > VERSION; git add .; git commit -qm a
is() { got="$("$here/version.sh" "$2" "$3" 2>/dev/null | sed -n "s/^$1=//p" || true)"; if [ "$got" = "$4" ]; then echo "  ok    $2 $3: $1=$4"; else echo "  FAIL  $2 $3: $1 is '$got', expected '$4'"; bad=1; fi; }
is version branch main 1.0.0-beta.1; is version branch canary 1.0.0-canary.1; is version branch release 1.0.0-release.1; is version branch release/1.0 1.0.0-release.1
is publish branch feature/x false; is publish branch mainline false; is publish branch my-release false
git tag 1.0.0-beta.1; git tag 1.0.0-beta.9; git tag 1.0.0-beta.10; git tag 1.0.0-canary.3
is version branch main 1.0.0-beta.11; is previous branch main 1.0.0-beta.10; is version branch canary 1.0.0-canary.4; is version branch release 1.0.0-release.1
git tag 1.0.0; is version tag 1.0.0 1.0.0; is channel tag 1.0.0 stable; is version branch main 1.0.1-beta.1; is previous branch main 1.0.0
git tag 1.0.9; git tag 1.0.10; is version branch main 1.0.11-beta.1; is previous tag 1.0.10 1.0.9
echo 1.1.0 > VERSION; is version branch main 1.1.0-beta.1
git checkout -q -b side; git commit -q --allow-empty -m b; git tag 2.0.0; is version tag 2.0.0 ""; git tag -d 2.0.0 > /dev/null
is version tag 1.0.0-beta.1 ""; is version tag v1.0.0 ""; is version tag 01.0.0 ""
git checkout -q main; echo 3.0.0 > VERSION; git commit -qam c; is publish branch main true; git tag 3.0.0-beta.1; is publish branch main false
mkdir -p .github scripts; touch README.md .github/x scripts/y; git add .; git commit -qm d; is publish branch main false; is publish branch canary true
echo code > app; git add .; git commit -qm e; is publish branch main true; is version branch main 3.0.0-beta.2
# Which pushes need a Mac
mac() { got="$(cd "$d" && "$here/needs-mac.sh" branch "$1" "$2" 2>/dev/null)"; if [ "$got" = "mac=$3" ]; then echo "  ok    $4: $got"; else echo "  FAIL  $4: '$got', expected mac=$3"; bad=1; fi; }
mac main HEAD~1 true "app changed since the last version"
git tag 3.0.0-beta.2; echo x >> README.md; git commit -qam f; mac main HEAD~1 false "only the README changed"
echo x >> scripts/y; git commit -qam g; mac main HEAD~1 true "a script changed"; mac main "" true "previous commit unknown"; mac main 0000000000000000000000000000000000000000 true "new branch"
git checkout -q -b docs/x; echo x >> README.md; git commit -qam h; mac docs/x "" false "branch with only text"
echo x >> app; git commit -qam i; echo x >> README.md; git commit -qam j; mac docs/x HEAD~1 true "branch with app changes, then text"
git checkout -q main; [ "$("$here/needs-mac.sh" tag 3.0.0 "" 2>/dev/null)" = mac=true ] || { echo "  FAIL  tag"; bad=1; }
echo nonsense > VERSION; is version branch main ""
if [ $bad = 0 ]; then echo "ALL PASS"; else echo "FAILED"; exit 1; fi
