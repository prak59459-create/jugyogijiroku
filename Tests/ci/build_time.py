#!/usr/bin/env python3
"""build_time.sh が残した記録から、コンパイルに時間がかかる段階・ファイル・関数・式を並べる。

usage: build_time.py BUILD_LOG STATS_DIR
"""
import collections
import json
import pathlib
import re
import sys

log, folder = sys.argv[1:3]
# 同じ関数は、ほかのファイルを調べる時にも出ることがあるので、いちばん長い 1 回だけを数える
functions, expressions = {}, {}
for line in open(log, errors="replace"):
    found = re.match(r"\s*([\d.]+)ms\t(.+?\.swift):(\d+):(\d+)(?:\t(.*))?", line)
    if not found:
        continue
    time, path, row, column, name = found.groups()
    place = path.split("/Sources/")[-1], int(row), int(column)
    kind = expressions if name is None else functions
    kind[place] = max(kind.get(place, (0, "")), (float(time), name or ""))


def show(title, rows, count):
    print(f"\n== {title}")
    for row in rows[:count]:
        print(row)


total, jobs = collections.Counter(), []
for path in pathlib.Path(folder).glob("*.json"):
    stats = json.loads(path.read_text() or "{}")
    walls = {key[len("time.swift."):-len(".wall")]: value for key, value in stats.items() if key.startswith("time.swift.") and key.endswith(".wall")}
    total.update(walls)
    if walls:
        jobs.append((max(walls.values()), path.name[:150]))
show("段階ごとの合計（秒）", [f"{time:8.1f} {name}" for name, time in total.most_common()], 40)
show("1 回のコンパイル（秒）", [f"{time:8.1f} {name}" for time, name in sorted(jobs, reverse=True)], 15)

files = collections.Counter()
for (path, _, _), (time, _) in functions.items():
    files[path] += time
print(f"\n関数の型を調べる時間の合計 {sum(files.values()) / 1000:.1f} 秒、{len(functions)} 個")
show("ファイル（ミリ秒）", [f"{time:8.0f} {path}" for path, time in files.most_common()], 60)
show("関数（ミリ秒）", [f"{time:8.0f} {path}:{row} {name[:110]}" for (path, row, _), (time, name) in sorted(functions.items(), key=lambda item: -item[1][0])], 80)
show("式（ミリ秒）", [f"{time:8.0f} {path}:{row}:{column}" for (path, row, column), (time, _) in sorted(expressions.items(), key=lambda item: -item[1][0])], 80)
