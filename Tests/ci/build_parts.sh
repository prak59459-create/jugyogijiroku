#!/bin/bash
# コンパイルのどの段階、どの部分に時間がかかるかを、swiftc を直に動かして測る。1 つのプロセスで順に行うので、並べて動かす時の重なりは入らない。
set -uo pipefail
cd "$(dirname "$0")/../../Minutes.swiftpm"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
work=$(mktemp -d)
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
common=(-sdk "$sdk" -target arm64-apple-ios26.0 -swift-version 5 -parse-as-library -enable-testing -enable-upcoming-feature MemberImportVisibility -module-cache-path "$work/cache")

measure() {
  local name=$1
  shift
  mkdir -p "$work/out"
  (cd "$work/out" && /usr/bin/time -l swiftc "${common[@]}" "$@" > "$work/log" 2> "$work/time") || grep -m3 "error" "$work/log" "$work/time"
  awk -v name="$name" '/ real /{real=$1; user=$3; system=$5} /maximum resident/{memory=$1/1e6} END{printf "%-44s 時間 %6.1f 秒  CPU %6.1f 秒  メモリ %5.0f MB\n", name, real, user+system, memory}' "$work/time"
  rm -rf "$work/out"
}

IFS=$'\n' read -r -d '' -a all < <(find "$PWD/Sources" -name '*.swift' | sort && printf '\0')
IFS=$'\n' read -r -d '' -a engine < <(find "$PWD/Sources/Engine" -name '*.swift' | sort && printf '\0')
IFS=$'\n' read -r -d '' -a typing < <(find "$PWD/Sources/Typing" -name '*.swift' | sort && printf '\0')
module="$work/module.swift"
app=(-module-name AppModule "$module" "${all[@]}")

measure "準備（1 回目は捨てる）" -typecheck "${app[@]}"
python3 ../Tests/ci/build_time.py "${common[@]}" "${app[@]}"
measure "全部、1 つにまとめて" -wmo -Onone -g -c "${app[@]}"
measure "全部、1 つにまとめて、-gnone" -wmo -Onone -gnone -c "${app[@]}"
measure "型を調べるまで" -wmo -typecheck "${app[@]}"
measure "SIL まで" -wmo -Onone -emit-sil -o /dev/null "${app[@]}"
measure "LLVM の IR まで" -wmo -Onone -g -emit-ir -o /dev/null "${app[@]}"
measure "全部、分けて、1 つずつ" -enable-batch-mode -j1 -Onone -g -c "${app[@]}"
measure "全部、分けて、3 つずつ" -enable-batch-mode -j3 -Onone -g -c "${app[@]}"
measure "全部、分けて、5 つずつ" -enable-batch-mode -j5 -Onone -g -c "${app[@]}"
measure "全部、ファイルごとに、3 つずつ" -disable-batch-mode -j3 -Onone -g -c "${app[@]}"
measure "Engine だけ" -wmo -Onone -g -c -module-name Engine "${engine[@]}"
measure "Engine の型を調べるまで" -wmo -typecheck -module-name Engine "${engine[@]}"
measure "Engine、-gnone" -wmo -Onone -gnone -c -module-name Engine "${engine[@]}"
measure "Typing だけ" -wmo -Onone -g -c -module-name Typing "${typing[@]}"
