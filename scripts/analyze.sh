#!/bin/bash
# Static analysis: Swift, shell scripts and workflows. Downloads pinned, checksummed tools into .tools/ on first use.
set -euo pipefail
cd "$(dirname "$0")/.."; T=.tools; mkdir -p $T
get() { # name url sha256
  [ -f "$T/$1.ok" ] && [ "$(cat "$T/$1.ok")" = "$3" ] && return
  rm -rf "${T:?}/$1"; mkdir -p "$T/$1"; curl -fsSL --retry 3 "$2" -o "$T/$1.archive"; echo "$3  $T/$1.archive" | shasum -a 256 -c - > /dev/null
  case "$2" in *.zip) unzip -q "$T/$1.archive" -d "$T/$1" ;; *) tar -xzf "$T/$1.archive" -C "$T/$1" ;; esac; rm "$T/$1.archive"; echo "$3" > "$T/$1.ok"; }
SL=https://github.com/realm/SwiftLint/releases/download/0.65.1; AL=https://github.com/rhysd/actionlint/releases/download/v1.7.12; SH=https://github.com/koalaman/shellcheck/releases/download/v0.12.0
if [ "$(uname -s)" = Darwin ]; then
  get swiftlint $SL/portable_swiftlint.zip c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
  get actionlint $AL/actionlint_1.7.12_darwin_arm64.tar.gz aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f
  get shellcheck $SH/shellcheck-v0.12.0.darwin.aarch64.tar.gz c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307
  dev="$(xcode-select -p)"; case "$dev" in *CommandLineTools*) export DYLD_FRAMEWORK_PATH="$dev/usr/lib" TOOLCHAIN_DIR="$dev" ;; esac      # no full Xcode here
else      # the pipeline runs this on 64-bit Intel Linux
  get swiftlint $SL/swiftlint_linux_amd64.zip caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d
  get actionlint $AL/actionlint_1.7.12_linux_amd64.tar.gz 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
  get shellcheck $SH/shellcheck-v0.12.0.linux.x86_64.tar.gz 11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e
fi
SC="$(find $T/shellcheck -name shellcheck -type f | head -1)"; LINT="$T/swiftlint/swiftlint"; [ ! -f "$LINT-static" ] || LINT="$LINT-static"
echo "Swift"; "$LINT" lint --strict --quiet ${GITHUB_ACTIONS:+--reporter github-actions-logging}
echo "Shell scripts"; "$SC" ./*.sh scripts/*.sh Packaging/*.sh
echo "Workflows"; "$T/actionlint/actionlint" -shellcheck "$SC"
echo "No problems found"
