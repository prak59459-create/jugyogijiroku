#!/bin/bash
# ファイルごとに分けてコンパイルし、それぞれにかかる時間を並べる
set -euo pipefail
cd "$(dirname "$0")/../../Minutes.swiftpm"
work=$(mktemp -d)
mkdir "$work/out" "$work/stats"
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
sources=$(find "$PWD/Sources" -name '*.swift' | sort)
cd "$work/out"
start=$(date +%s)
swiftc -c -Onone -g -disable-batch-mode -j4 -stats-output-dir "$work/stats" -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios26.0 \
  -swift-version 5 -parse-as-library -enable-testing -enable-upcoming-feature MemberImportVisibility -module-name AppModule "$work/module.swift" $sources
echo "ファイルごとに 4 つずつ: $(($(date +%s) - start)) 秒"
python3 - "$work/stats" <<'PY'
import collections, json, pathlib, re, sys
rows, folders, total = [], collections.Counter(), collections.Counter()
for path in sorted(pathlib.Path(sys.argv[1]).glob("*.json")):
    stats = json.loads(path.read_text() or "{}")
    if not rows:
        print("記録の例", path.name, json.dumps({key: value for key, value in stats.items() if key.startswith("time.")})[:3000])
    process = {key.rsplit(".", 1)[1]: value for key, value in stats.items() if key.startswith("time.swift-frontend")}
    stages = {key[len("time.swift."):-len(".wall")]: value for key, value in stats.items() if key.startswith("time.swift.") and key.endswith(".wall")}
    name = re.search(r"AppModule-(.+?\.swift|all)-", path.name)
    rows.append((process.get("user", 0) + process.get("sys", 0) or process.get("wall", 0), name.group(1) if name else path.name, stages))
    total.update(stages)
print("合計", round(sum(row[0] for row in rows), 1), "秒", len(rows), "個")
for name, value in total.most_common(16): print(f"{value:8.1f} {name}")
print()
for spent, name, stages in sorted(rows, reverse=True)[:110]:
    print(f"{spent:6.2f} {name:34} 型 {stages.get('perform-sema', 0):5.2f} SIL {stages.get('SILGen', 0):5.2f} IR {stages.get('IRGen', 0):5.2f}")
print("いちばん短いもの", [(round(spent, 2), name) for spent, name, _ in sorted(rows)[:8]])
PY
