"""アプリの部分（Minutes.swiftpm/Package.swift の targets）を、使われる順に読む"""
import os
import re
import subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "Minutes.swiftpm"))


class Part:
    def __init__(self, name, needs, folder):
        self.name, self.needs, self.folder = name, needs, folder

    @property
    def files(self):
        return sorted(os.path.join(place, name) for place, _, names in os.walk(self.folder) for name in names if name.endswith(".swift"))


def parts():
    with open(os.path.join(ROOT, "Package.swift"), encoding="utf-8") as file:
        text = file.read()
    found = []
    for block in re.split(r"\.(?:executableTarget|target)\(", text)[1:]:
        needs = re.search(r"dependencies: \[(.*?)\]", block, re.S)
        found.append(Part(
            re.search(r'name: "(\w+)"', block).group(1), re.findall(r'"(\w+)"', needs.group(1)) if needs else [],
            os.path.join(ROOT, re.search(r'path: "([^"]+)"', block).group(1))))
    return found


def flags(part, modules, sdk="iphoneos", target="arm64-apple-ios26.0"):
    """Swift Playground と同じ指定。modules は、できた部分を置くフォルダ。"""
    path = subprocess.run(["xcrun", "--sdk", sdk, "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
    return ["-Onone", "-sdk", path, "-target", target, "-swift-version", "5", "-parse-as-library", "-module-name", part.name,
            "-enable-upcoming-feature", "MemberImportVisibility", "-I", modules]
