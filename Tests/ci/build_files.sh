#!/bin/bash
# アプリのファイルを 1 つずつ中身まで組み立て、コンパイラのメモリと時間と、できたものの大きさを測る
# usage: build_files.sh App Views ...   (all は、全部を 1 回で組み立てる分)
set -uo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
find "$PWD/Minutes.swiftpm/Sources" -name '*.swift' | sort > "$work/files"
echo "$work/module.swift" >> "$work/files"
flags="-target arm64-apple-ios26.0 -sdk $sdk -Onone -gline-tables-only -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"
# マクロを広げるための部品の場所は、swiftc に聞く
plugins=$(swiftc "-###" -c "$work/module.swift" -sdk "$sdk" -target arm64-apple-ios26.0 2>&1 | head -1 | tr -d "\"'" | tr ' ' '\n' | grep -A1 -E '^-(plugin-path|external-plugin-path|in-process-plugin-server-path)$' | grep -v '^--$' | tr '\n' ' ')
echo "$plugins"

run() {
  local name=$1
  rm -rf "$work/out"
  mkdir "$work/out"
  awk -v out="$work/out" '{ print out "/" NR ".o" }' "$work/primary" > "$work/objects"
  /usr/bin/time -l swiftc -frontend -c -filelist "$work/files" -primary-filelist "$work/primary" -output-filelist "$work/objects" $flags $plugins > "$work/log" 2>&1
  local code=$?
  printf '%s\t%s\t%s\t%s\t%s\n' "$(awk '/peak memory footprint/ { printf "%.0f", $1 / 1e6 }' "$work/log")" "$(awk '/ real / { printf "%.1f", $3 + $5 }' "$work/log")" "$(cat "$work"/out/*.o 2>/dev/null | wc -c | awk '{ printf "%.0f", $1 / 1e3 }')" "$(tr '\n' '\0' < "$work/primary" | xargs -0 cat | wc -l | tr -d ' ')" "$name exit=$code"
  [ $code = 0 ] || grep "error:" "$work/log" | sort -u | head -3 | cut -c1-300
}

echo "$work/module.swift" > "$work/primary"
run warm
run base
for group in "$@"; do
  if [ "$group" = all ]; then
    cp "$work/files" "$work/primary"
    run "whole"
    continue
  fi
  grep -E "/Sources/($group)/" "$work/files" > "$work/primary"
  run "= $group"
  grep -E "/Sources/($group)/" "$work/files" > "$work/each"
  while read -r file; do
    echo "$file" > "$work/primary"
    run "${file#*Sources/}" < /dev/null
  done < "$work/each" | sort -rn
done
