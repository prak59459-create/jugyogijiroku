#!/bin/bash
# コンパイラが 1 回に使うメモリを、前に iPad で動いた版、今の版、LocalLLM で比べる
# usage: build_memory.sh before|last|now|llm|flags|solver
set -uo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target=arm64-apple-ios26.0
case $1 in
  before) git worktree add -q --detach "$work/tree" 00ac003; sources="$work/tree/Minutes.swiftpm/Sources" ;;
  last) git worktree add -q --detach "$work/tree" f8bfbbb; sources="$work/tree/Minutes.swiftpm/Sources" ;;
  llm) git clone -q --depth 1 https://github.com/prak59459-create/LocalLLM "$work/tree"; sources="$work/tree/LocalLLM.swiftpm/Sources"; target=arm64-apple-ios18.0 ;;
  *) sources="$root/Minutes.swiftpm/Sources" ;;
esac
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
[ "$1" = llm ] && : > "$work/module.swift"
files=$(find "$sources" -name '*.swift' | sort)
echo "$1: $(echo "$files" | wc -l | tr -d " ") files, $(cat $files | wc -l | tr -d " ") lines"; swiftc --version 2>&1 | head -1; sysctl -n hw.ncpu hw.memsize
flags="-Onone -sdk $sdk -target $target -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"

run() {
  local name=$1
  shift
  rm -rf "$work/out" "$work/stats"
  mkdir "$work/out" "$work/stats"
  cd "$work/out"
  /usr/bin/time -l swiftc "$@" $flags -stats-output-dir "$work/stats" "$work/module.swift" $files > "$work/log" 2>&1
  local code=$?
  echo "== ${name} [exit ${code}]: $(awk '/ real / { wall = $1; cpu = $3 + $5 } /maximum resident/ { memory = $1 / 1e6 } END { printf "%.0f 秒、CPU %.0f 秒、いちばん大きいもの %.0f MB", wall, cpu, memory }' "$work/log")"
  grep -E "error:|crash|Stack dump|Assertion|signal|^[0-9]+\.	" "$work/log" | sort | uniq -c | sort -rn | cut -c1-260 | head -30
  python3 - "$work/stats" <<'PY'
import json, pathlib, re, sys
rows = []
for path in pathlib.Path(sys.argv[1]).glob("*.json"):
    try: stats = json.loads(path.read_text() or "{}")
    except ValueError: continue
    if "swift-frontend" not in path.name: continue
    memory = next((value for key, value in stats.items() if key.endswith("MaxMallocUsage")), 0)
    spent = sum(value for key, value in stats.items() if re.fullmatch(r"time\.swift-frontend\..*\.(user|sys)", key))
    name = re.search(r"-AppModule-(.+?)-arm64", path.name)
    rows.append((memory / 1e6, spent, name.group(1) if name else path.name[:60]))
for memory, spent, name in sorted(rows, reverse=True)[:14]: print(f"  {memory:6.0f} MB {spent:6.1f} 秒 {name}")
PY
  cd "$root"
}

run "準備" -typecheck
case $1 in
  flags)
    preview="-Xfrontend -enable-implicit-dynamic -Xfrontend -enable-private-imports -Xfrontend -enable-dynamic-replacement-chaining"
    run "プレビュー用の旗" -c -enable-batch-mode -j4 -gline-tables-only -enable-testing $preview
    run "プレビュー用の旗を 1 回で" -c -wmo -gline-tables-only -enable-testing $preview
    ;;
  solver)
    for limit in 100000000 50000000 25000000 12000000 6000000; do run "式に使うメモリの上限 ${limit}" -typecheck -Xfrontend -solver-memory-threshold=$limit; done
    ;;
  *)
    run "25 個ずつ" -c -enable-batch-mode -j4 -g
    run "1 回で全部" -c -wmo -g
    ;;
esac
