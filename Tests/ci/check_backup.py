"""アプリの中のデータと、外に写したものが同じかを確かめる。使い方: python3 check_backup.py <アプリのデータのフォルダ> <写しのフォルダ>"""

import sys
import time
import unicodedata
from pathlib import Path

app, copy = Path(sys.argv[1]), Path(sys.argv[2])
folders = {
    "議事録": (app / "Documents/Minutes", ["*.md"]),
    "録音": (app / "Documents/Recordings", ["*/lesson.json", "*/transcript.json", "*/thinking.txt", "*/audio.m4a", "*/audio.caf"]),
    "データ": (app / "Library/Application Support/Minutes", ["settings.json", "homework.json", "names.json", "typing.json", "study.json", "extras.json", "AI/*.json", "Attachments/*/*"]),
}


def files(root, patterns):
    found = [path for pattern in patterns for path in root.glob(pattern) if path.is_file()]
    return {unicodedata.normalize("NFC", str(path.relative_to(root))): path.read_bytes() for path in found}


def compare():
    problems, count = [], 0
    for name, (root, patterns) in folders.items():
        here, there = files(root, patterns), files(copy / name, ["**/*"])
        count += len(here)
        for path in sorted(here.keys() | there.keys()):
            if path not in there:
                problems.append(f"{name}/{path}: 写しがない")
            elif path not in here:
                problems.append(f"{name}/{path}: アプリにない")
            elif here[path] != there[path]:
                problems.append(f"{name}/{path}: 中身が違う")
    return problems, count


# アプリは、変わってから少し待って写す
for _ in range(18):
    problems, count = compare()
    if count and not problems:
        break
    time.sleep(5)
print(f"{count}個のファイル")
for path in sorted(files(copy / "ゴミ箱", ["**/*"])):
    print(f"ゴミ箱: {path}")
if problems or not count:
    sys.exit("\n".join(problems) or "アプリにデータがない")
