#!/usr/bin/env python3
"""コンパイラが型を調べるのに時間がかかる関数と式を並べる。iPad の Swift Playground でのビルドを速くするために使う。

usage: build_time.py SWIFTC_ARGS... SOURCES...
"""
import collections
import re
import subprocess
import sys
import time

FLAGS = ["-Xfrontend", "-debug-time-function-bodies", "-Xfrontend", "-debug-time-expression-type-checking"]
started = time.time()
run = subprocess.run(["swiftc", "-typecheck", "-wmo", *FLAGS, *sys.argv[1:]], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
print(f"型を調べる時間 {time.time() - started:.1f} 秒")
functions, expressions, strange = {}, {}, []
for line in run.stdout.splitlines():
    found = re.match(r"\s*([\d.]+)ms\s+(.+?\.swift):(\d+):(\d+)\s*(.*)", line)
    if not found:
        strange.append(line)
        continue
    spent, path, row, column, name = found.groups()
    place = path.split("/Sources/")[-1], int(row), int(column)
    kind = functions if re.search(r"getter|method|initializer|closure|function|setter|observer|deinit|accessor|subscript|didSet|willSet", name) else expressions
    kind[place] = max(kind.get(place, (0, "")), (float(spent), name))
if run.returncode:
    sys.exit("\n".join(strange[-30:]))


def show(title, rows, count):
    print(f"\n== {title}")
    print("\n".join(rows[:count]))


files, folders = collections.Counter(), collections.Counter()
for (path, _, _), (spent, _) in functions.items():
    files[path] += spent
    folders[path.split("/")[0]] += spent
print(f"関数 {len(functions)} 個で {sum(files.values()) / 1000:.1f} 秒、式 {len(expressions)} 個で {sum(spent for spent, _ in expressions.values()) / 1000:.1f} 秒")
show("フォルダ（ミリ秒）", [f"{spent:8.0f} {path}" for path, spent in folders.most_common()], 20)
show("ファイル（ミリ秒）", [f"{spent:8.0f} {path}" for path, spent in files.most_common()], 40)
order = lambda kind: sorted(kind.items(), key=lambda item: -item[1][0])
show("関数（ミリ秒）", [f"{spent:8.0f} {path}:{row} {name.split('@/')[0][:90]}" for (path, row, _), (spent, name) in order(functions)], 90)
show("式（ミリ秒）", [f"{spent:8.0f} {path}:{row}:{column} {name[:60]}" for (path, row, column), (spent, name) in order(expressions)], 150)
show("ほかの行", [line[:200] for line in strange], 12)
