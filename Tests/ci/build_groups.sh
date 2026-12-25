#!/bin/bash
# アプリのどの部分が、コンパイラのメモリと時間を使うかを測る。1 つのフォルダだけを中身まで組み立て、ほかは名前だけ読む。
# usage: build_groups.sh Views App ...   (none は、名前だけ読む分)
set -uo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
find "$PWD/Minutes.swiftpm/Sources" -name '*.swift' | sort > "$work/files"
echo "$work/module.swift" >> "$work/files"
flags="-target arm64-apple-ios26.0 -sdk $sdk -Onone -gline-tables-only -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"

run() {
  local name=$1
  rm -rf "$work/out"
  mkdir "$work/out"
  cp "$work/primary" "$work/primary.$name"
  awk -v out="$work/out" '{ file = $0; sub(/.*\//, "", file); print out "/" NR "-" file ".o" }' "$work/primary" > "$work/objects"
  /usr/bin/time -l swiftc -frontend -c -filelist "$work/files" -primary-filelist "$work/primary" -output-filelist "$work/objects" $flags > "$work/log" 2>&1
  local code=$?
  echo "== ${name} [exit ${code}] $(wc -l < "$work/primary" | tr -d ' ') files, $(tr '\n' '\0' < "$work/primary" | xargs -0 cat | wc -l | tr -d ' ') lines: $(awk '/ real / { cpu = $3 + $5 } /maximum resident/ { rss = $1 / 1e6 } /peak memory footprint/ { peak = $1 / 1e6 } END { printf "CPU %.0f s, RSS %.0f MB, footprint %.0f MB", cpu, rss, peak }' "$work/log"), objects $(cat "$work"/out/*.o | wc -c | awk '{ printf "%.1f", $1 / 1e6 }') MB"
  [ $code = 0 ] || head -20 "$work/log" | cut -c1-300
  ls -l "$work/out" | awk 'NR > 1 { print $5, $NF }' | sort -rn | head -${2:-12} | awk '{ printf "   %6.0f KB %s\n", $1 / 1e3, $2 }'
}

echo "$work/module.swift" > "$work/primary"
run warm 1
for group in "$@"; do
  if [ "$group" = none ]; then echo "$work/module.swift" > "$work/primary"; elif [ "$group" = all ]; then cp "$work/files" "$work/primary"; else grep -E "/Sources/($group)/" "$work/files" > "$work/primary"; fi
  run "$(echo "$group" | tr '/|' '__')"
done
