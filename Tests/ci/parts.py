#!/usr/bin/env python3
"""アプリの部分（Minutes.swiftpm/Package.swift の targets）を、Swift Playground と同じ指定で、1 つずつコンパイルする。

usage: parts.py memory     コンパイラが使うメモリを調べ、LIMIT (MiB) を超える部分があれば失敗にする
       parts.py previews   Swift Playground のプレビューで壊れる書き方がないか確かめる
       parts.py check      エラーと警告を全部出す。アプリを組み立てるより早く分かる。

iPad の Swift Playground は、部分ごとに全部のファイルを 1 回でコンパイルし、メモリが 1024 MiB を超えると
何も言わずに止まって「Build failed」とだけ出す。
"""
import concurrent.futures
import ctypes
import os
import re
import subprocess
import sys
import tempfile
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "Minutes.swiftpm"))


class Part:
    def __init__(self, name, needs, folder):
        self.name, self.needs, self.folder = name, needs, folder

    @property
    def files(self):
        return sorted(os.path.join(place, name) for place, _, names in os.walk(self.folder) for name in names if name.endswith(".swift"))


def parts():
    """使われる部分が先に来る順"""
    with open(os.path.join(ROOT, "Package.swift"), encoding="utf-8") as file:
        text = file.read()
    found = []
    for block in re.split(r"\.(?:executableTarget|target)\(", text)[1:]:
        needs = re.search(r"dependencies: \[(.*?)\]", block, re.S)
        found.append(Part(
            re.search(r'name: "(\w+)"', block).group(1), re.findall(r'"(\w+)"', needs.group(1)) if needs else [],
            os.path.join(ROOT, re.search(r'path: "([^"]+)"', block).group(1))))
    ordered = []
    while len(ordered) < len(found):
        done = {part.name for part in ordered}
        ordered.append(next(part for part in found if part.name not in done and done.issuperset(part.needs)))
    return ordered


def flags(part, modules, sdk="iphoneos", target="arm64-apple-ios26.0"):
    """modules は、できた部分を置くフォルダ"""
    path = subprocess.run(["xcrun", "--sdk", sdk, "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
    return ["-Onone", "-sdk", path, "-target", target, "-swift-version", "5", "-parse-as-library", "-module-name", part.name,
            "-enable-upcoming-feature", "MemberImportVisibility", "-I", modules]


def emit(part, modules):
    return ["-emit-module", "-emit-module-path", os.path.join(modules, part.name + ".swiftmodule")]


class Watch:
    """動いているコンパイラの、これまででいちばん大きいメモリ"""

    def __init__(self):
        self.library = ctypes.CDLL("/usr/lib/libproc.dylib")

    def peak(self, pid):
        info = (ctypes.c_uint64 * 128)()
        # rusage_info_v4 の ri_lifetime_max_phys_footprint。初めの 2 つは識別子。
        return info[2 + 28] if self.library.proc_pid_rusage(pid, 4, ctypes.byref(info)) == 0 else 0


def memory():
    limit = float(os.environ.get("LIMIT", "inf"))
    modules, watch, heavy = tempfile.mkdtemp(), Watch(), []
    for part in parts():
        out = tempfile.mkdtemp()
        with open(os.path.join(out, "log"), "w+", encoding="utf-8", errors="replace") as log:
            started, peak = time.time(), 0
            run = subprocess.Popen(["swiftc", "-c", "-wmo", "-g", "-enable-testing", *flags(part, modules), *emit(part, modules), *part.files], cwd=out, stdout=log, stderr=log)
            while run.poll() is None:
                time.sleep(0.05)
                for pid in subprocess.run(["pgrep", "-P", str(run.pid)], capture_output=True, text=True).stdout.split():
                    peak = max(peak, watch.peak(int(pid)) / 2 ** 20)
            log.seek(0)
            if run.returncode:
                sys.exit(log.read()[-6000:])
        print(f"{part.name:16} {len(part.files):4} ファイル {time.time() - started:4.0f} 秒 {peak:5.0f} MiB", flush=True)
        if peak > limit or not peak:
            heavy.append(part.name)
    if heavy:
        sys.exit(f"::error::{'、'.join(heavy)} は、コンパイラのメモリが {limit:.0f} MiB を超えます。iPad で「Build failed」になる前に、部分を分けてください。")


def previews():
    sdk, target = "iphonesimulator", f"{os.uname().machine.replace('arm64e', 'arm64')}-apple-ios26.0-simulator"
    modules, work = tempfile.mkdtemp(), tempfile.mkdtemp()
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "check_preview_literals.py")

    def check(part):
        run = subprocess.run([sys.executable, script, os.path.join(work, part.name), "--", *flags(part, modules, sdk, target), *part.files],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        print(f"== {part.name}\n{run.stdout}", flush=True)
        return run.returncode

    for part in parts():
        subprocess.run(["swiftc", "-wmo", *flags(part, modules, sdk, target), *emit(part, modules), *part.files], cwd=work, check=True, capture_output=True)
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        if any(pool.map(check, parts())):
            sys.exit(1)


def check():
    sdk, target = "iphonesimulator", f"{os.uname().machine.replace('arm64e', 'arm64')}-apple-ios26.0-simulator"
    modules, broken, found = tempfile.mkdtemp(), set(), False
    for part in parts():
        if broken.intersection(part.needs):
            broken.add(part.name)
            print(f"== {part.name} は、使う部分が壊れているので調べない", flush=True)
            continue
        run = subprocess.run(["swiftc", "-wmo", *flags(part, modules, sdk, target), *emit(part, modules), *part.files], cwd=modules, capture_output=True, text=True, errors="replace")
        lines = sorted({line for line in run.stderr.splitlines() if re.search(r"\.swift:\d+:\d+: (error|warning): ", line)})
        print(f"== {part.name}", *lines, sep="\n", flush=True)
        found = found or bool(lines)
        if run.returncode:
            broken.add(part.name)
            print(run.stderr[-3000:] if not lines else "", flush=True)
    if broken or found:
        sys.exit(1)


if __name__ == "__main__":
    work = {"memory": memory, "previews": previews, "check": check}.get("".join(sys.argv[1:]))
    if not work:
        sys.exit(__doc__)
    work()
