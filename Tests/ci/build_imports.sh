#!/bin/bash
# 部品（フレームワーク）ごとに、初めて使う時の準備にかかる時間を測る。SwiftUI の準備が済んだ所へ、1 つずつ足して比べる。
set -uo pipefail
cd "$(dirname "$0")/../../Minutes.swiftpm"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
work=$(mktemp -d)
# 準備したものの中に場所が書かれるので、いつも同じ場所に置く
cache="$work/cache"
now() { perl -MTime::HiRes=time -e 'printf "%.1f", time'; }

measure() {
  local name=$1 start end
  shift
  printf 'import %s\n' "$@" > "$work/$name.swift"
  start=$(now)
  swiftc -typecheck -sdk "$sdk" -target arm64-apple-ios26.0 -swift-version 5 -module-cache-path "$cache" "$work/$name.swift" 2>&1 | grep -m2 "error"
  end=$(now)
  echo "$name $(echo "$end - $start" | bc) 秒、$(find "$cache" -type f | wc -l | tr -d ' ') 個、$(du -sm "$cache" | cut -f1) MB"
}

measure Foundation Foundation
measure UIKit Foundation UIKit
measure SwiftUI Foundation UIKit SwiftUI
measure SwiftUI-2 Foundation UIKit SwiftUI
cp -Rp "$cache" "$work/base"
for name in $(grep -rhoE "^(@preconcurrency )?import [A-Za-z_]+" --include='*.swift' Sources | sed 's/.*import //' | sort -u | grep -vE "^(Foundation|UIKit|SwiftUI)$"); do
  rm -rf "$cache"
  cp -Rp "$work/base" "$cache"
  measure "$name" Foundation UIKit SwiftUI "$name"
done
rm -rf "$cache"
cp -Rp "$work/base" "$cache"
measure All $(grep -rhoE "^(@preconcurrency )?import [A-Za-z_]+" --include='*.swift' Sources | sed 's/.*import //' | sort -u)
find "$cache" -name '*.swiftmodule' -exec du -k {} + | sort -rn | head -40
