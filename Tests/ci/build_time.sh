#!/bin/bash
# iPad 用に、Swift Playground と同じく最適化なしでアプリをビルドし、どこに時間がかかるかを調べる。
# usage: build_time.sh OUTPUT_DIR
set -euo pipefail
mkdir -p "$1/stats"
out=$(cd "$1" && pwd)
cd "$(dirname "$0")/../../Minutes.swiftpm"

build() {
  local name=$1 start
  shift
  start=$(date +%s)
  xcodebuild build -scheme Minutes -destination "generic/platform=iOS" -derivedDataPath "$out/$name" CODE_SIGNING_ALLOWED=NO "$@" \
    > "$out/$name.log" 2>&1 || { grep -E "error:" "$out/$name.log" || tail -50 "$out/$name.log"; exit 1; }
  echo "$name: $(($(date +%s) - start)) 秒"
}

build plain -showBuildTimingSummary
sed -n '/Build Timing Summary/,$p' "$out/plain.log" | head -30
build whole SWIFT_COMPILATION_MODE=wholemodule
build timed OTHER_SWIFT_FLAGS="\$(inherited) -Xfrontend -debug-time-function-bodies -Xfrontend -debug-time-expression-type-checking -stats-output-dir $out/stats"
python3 ../Tests/ci/build_time.py "$out/timed.log" "$out/stats"
