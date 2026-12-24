#!/bin/bash
# 前の版（1 つ目の引数のコミット）と今の版を、iPad と同じ種類の CPU で組み立てて比べる
set -uo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
git worktree add -q --detach "$work/before" "$1"
flags="-Onone -g -sdk $sdk -target arm64-apple-ios26.0 -swift-version 5 -parse-as-library -enable-testing -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"

run() {
  local name=$1 tree=$2
  shift 2
  rm -rf "$work/out"
  mkdir "$work/out"
  cd "$work/out"
  /usr/bin/time -l swiftc "$@" $flags "$work/module.swift" $(find "$tree/Minutes.swiftpm/Sources" -name '*.swift' | sort) > "$work/log" 2>&1 || grep -m5 "error:" "$work/log"
  echo "$name: $(awk '/ real / { wall = $1; cpu = $3 + $5 } /maximum resident/ { memory = $1 / 1e6 } END { printf "%.1f 秒（CPU %.1f 秒、いちばん大きいコンパイラ %.0f MB）", wall, cpu, memory }' "$work/log")"
  cd "$root"
}

run "準備" "$root" -typecheck
for round in 1 2; do
  for tree in before now; do
    path=$root
    [ $tree = before ] && path=$work/before
    run "$tree 型だけ" "$path" -typecheck
    run "$tree 3 つずつ" "$path" -c -enable-batch-mode -j3
    [ $round = 1 ] && echo "$tree 大きさ $(cat "$work"/out/*.o | wc -c) バイト"
  done
done
ls -l "$work"/out/*.o | awk '{ print $5, $9 }' | sort -rn | sed 's|/.*/||' | head -70
