#!/usr/bin/env python3
"""コンパイラが型を調べるのに時間がかかる関数と式を並べ、LIMIT ミリ秒を超える式があれば失敗にする。

iPad の Swift Playground でのビルドが、また遅くならないようにするためのもの。遅い式は、型を書くか、小さい関数に分ける。

usage: LIMIT=500 build_time.py
"""
import collections
import os
import re
import subprocess
import sys
import tempfile
import time

import parts

FLAGS = ["-Xfrontend", "-debug-time-function-bodies", "-Xfrontend", "-warn-long-expression-type-checking=15"]
modules = tempfile.mkdtemp()
lines = []
for part in parts.parts():
    started = time.time()
    run = subprocess.run(["swiftc", "-wmo", *FLAGS, *parts.flags(part, modules), *parts.emit(part, modules), *part.files],
                         cwd=modules, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    print(f"{part.name} の型を調べる時間 {time.time() - started:.1f} 秒", flush=True)
    if run.returncode:
        sys.exit(run.stdout[-6000:])
    lines += run.stdout.splitlines()
functions, expressions, strange = {}, {}, []
for line in lines:
    if found := re.match(r"\s*([\d.]+)ms\s+(.+?\.swift):(\d+):(\d+)\s*(.*)", line):
        spent, path, row, column, name = found.groups()
        kind = functions
    elif found := re.match(r"(.+?\.swift):(\d+):(\d+): warning: (.*?) took (\d+)ms to type-check", line):
        path, row, column, name, spent = found.groups()
        kind = expressions
    else:
        strange.append(line)
        continue
    place = os.path.relpath(path, parts.ROOT), int(row), int(column)
    kind[place] = max(kind.get(place, (0, "")), (float(spent), name))


def show(title, rows, count):
    print(f"\n== {title}")
    print("\n".join(rows[:count]))


files, folders = collections.Counter(), collections.Counter()
for (path, _, _), (spent, _) in functions.items():
    files[path] += spent
    folders[path.split("/")[0]] += spent
print(f"関数 {len(functions)} 個で {sum(files.values()) / 1000:.1f} 秒、式 {len(expressions)} 個で {sum(spent for spent, _ in expressions.values()) / 1000:.1f} 秒")
show("フォルダ（ミリ秒）", [f"{spent:8.0f} {path}" for path, spent in folders.most_common()], 20)
show("ファイル（ミリ秒）", [f"{spent:8.0f} {path}" for path, spent in files.most_common()], 20)
order = lambda kind: sorted(kind.items(), key=lambda item: -item[1][0])
show("関数（ミリ秒）", [f"{spent:8.0f} {path}:{row} {name.split('@/')[0][:90]}" for (path, row, _), (spent, name) in order(functions)], 40)
show("式（ミリ秒）", [f"{spent:8.0f} {path}:{row}:{column}" for (path, row, column), (spent, _) in order(expressions)], 40)
limit = float(os.environ.get("LIMIT", "inf"))
slow = [f"{path}:{row}:{column} {spent:.0f} ミリ秒" for (path, row, column), (spent, _) in order(expressions) if spent > limit]
if slow:
    sys.exit("\n遅すぎる式:\n" + "\n".join(slow))
