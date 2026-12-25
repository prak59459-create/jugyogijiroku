#!/bin/bash
# アプリ全体を 1 回で組み立てる時に、どの段でコンパイラのメモリが増えるかを測る
# usage: build_phases.sh now|llm
set -uo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target=arm64-apple-ios26.0
case $1 in
  now) sources="$PWD/Minutes.swiftpm/Sources" ;;
  llm) git clone -q --depth 1 https://github.com/prak59459-create/LocalLLM "$work/tree"; sources="$work/tree/LocalLLM.swiftpm/Sources"; target=arm64-apple-ios18.0 ;;
esac
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
files=$(find "$sources" -name '*.swift' | sort)
echo "$1: $(echo "$files" | wc -l | tr -d ' ') files, $(cat $files | wc -l | tr -d ' ') lines"
mkdir "$work/out"
cd "$work/out"
flags="-wmo -Onone -sdk $sdk -target $target -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"
swiftc -typecheck $flags "$work/module.swift" > /dev/null 2>&1
for mode in "-typecheck" "-emit-silgen" "-emit-sil" "-emit-irgen -gnone" "-emit-irgen -gline-tables-only" "-emit-irgen -g" "-c -gnone" "-c -gline-tables-only" "-c -gline-tables-only -num-threads 4"; do
  rm -rf "$work"/out/*
  output="-o $work/out/result"
  case $mode in *num-threads*|-typecheck) output="" ;; esac
  /usr/bin/time -l swiftc $mode $output $flags "$work/module.swift" $files > "$work/log" 2>&1
  echo "== $1 $mode [exit $?]: $(awk '/ real / { wall = $1; cpu = $3 + $5 } /maximum resident/ { rss = $1 / 1e6 } /peak memory footprint/ { peak = $1 / 1e6 } END { printf "%.0f s, CPU %.0f s, RSS %.0f MB, footprint %.0f MB", wall, cpu, rss, peak }' "$work/log") output $(du -sm "$work/out" | cut -f1) MB"
  grep "error:" "$work/log" | sort -u | head -5
done
