"""アプリが落ちた時の記録 (.ips) から、理由と場所だけを出す。使い方: python3 crashes.py 記録のファイル..."""

import json
import sys
from pathlib import Path

for path in map(Path, sys.argv[1:]):
    # 1 行目は見出しで、その後が本文
    report = json.loads(path.read_text(encoding="utf-8", errors="replace").partition("\n")[2])
    print(f"----- {path.name} {report.get('captureTime', '')} -----")
    for name in ["exception", "termination", "asi"]:
        if name in report:
            print(f"{name}: {json.dumps(report[name], ensure_ascii=False)}")
    threads = report.get("threads", [])
    frames = threads[report["faultingThread"]]["frames"] if threads and "faultingThread" in report else []
    images = report.get("usedImages", [])
    for title, stack in [("例外の場所", report.get("lastExceptionBacktrace", [])), ("落ちた場所", frames)]:
        if stack:
            print(title)
        for frame in stack[:40]:
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) in range(len(images)) else "?"
            source = f" {frame['sourceFile']}:{frame.get('sourceLine', '?')}" if "sourceFile" in frame else ""
            print(f"  {image}: {frame.get('symbol', hex(frame.get('imageOffset', 0)))}{source}")
