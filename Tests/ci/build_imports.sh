#!/bin/bash
# 部品（フレームワーク）ごとに、初めて使う時の準備にかかる時間を測る。SwiftUI の準備が済んだ所へ、1 つずつ足して比べる。
set -uo pipefail
cd "$(dirname "$0")/../../Minutes.swiftpm"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
work=$(mktemp -d)
now() { perl -MTime::HiRes=time -e 'printf "%.1f", time'; }
check() { swiftc -typecheck -sdk "$sdk" -target arm64-apple-ios26.0 -swift-version 5 -module-cache-path "$1" "$2" > "$2.log" 2>&1 || head -3 "$2.log"; }

measure() {
  local name=$1 cache=$2 start
  shift 2
  printf 'import %s\n' "$@" > "$work/$name.swift"
  start=$(now)
  check "$cache" "$work/$name.swift"
  echo "$name $(echo "$(now) - $start" | bc) 秒、$(find "$cache" -type f | wc -l | tr -d ' ') 個、$(du -sm "$cache" | cut -f1) MB"
}

measure Foundation "$work/base" Foundation
measure UIKit "$work/base" Foundation UIKit
measure SwiftUI "$work/base" Foundation UIKit SwiftUI
measure SwiftUI-2 "$work/base" Foundation UIKit SwiftUI
extra() {
  cp -R "$work/base" "$work/cache-$1"
  measure "$1" "$work/cache-$1" Foundation UIKit SwiftUI "$1"
  rm -rf "$work/cache-$1"
}
export -f extra measure check now
export work sdk
grep -rhoE "^(@preconcurrency )?import [A-Za-z_]+" --include='*.swift' Sources | sed 's/.*import //' | sort -u | grep -vE "^(Foundation|UIKit|SwiftUI)$" \
  | xargs -P 2 -I{} bash -c 'extra {}' | sort -k2 -rn
