#!/bin/bash
# アプリ全体を 1 回で組み立てる時の、コンパイラのメモリ
# usage: build_whole.sh now|llm|before
set -uo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target=arm64-apple-ios26.0
case $1 in
  now) sources="$PWD/Minutes.swiftpm/Sources" ;;
  llm) git clone -q --depth 1 https://github.com/prak59459-create/LocalLLM "$work/tree"; sources="$work/tree/LocalLLM.swiftpm/Sources"; target=arm64-apple-ios18.0 ;;
  *) git worktree add -q --detach "$work/tree" "$1"; sources="$work/tree/Minutes.swiftpm/Sources" ;;
esac
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
files=$(find "$sources" -name '*.swift' | sort)
echo "$1: $(echo "$files" | wc -l | tr -d ' ') files, $(cat $files | wc -l | tr -d ' ') lines"
mkdir "$work/out"
cd "$work/out"
for debug in "-gline-tables-only" "-g"; do
  /usr/bin/time -l swiftc -c -wmo -Onone $debug -sdk "$sdk" -target $target -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility \
    -module-name AppModule -module-cache-path "$work/cache" "$work/module.swift" $files > "$work/log" 2>&1
  echo "== $1 $debug [exit $?]: $(awk '/ real / { wall = $1; cpu = $3 + $5 } /maximum resident/ { rss = $1 / 1e6 } /peak memory footprint/ { peak = $1 / 1e6 } END { printf "%.0f s, CPU %.0f s, RSS %.0f MB, footprint %.0f MB", wall, cpu, rss, peak }' "$work/log")"
  grep "error:" "$work/log" | sort -u | head -10
done
