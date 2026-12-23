#!/usr/bin/env python3
"""Write the app's GPU shader source to a .metal file, exactly as the app hands it to the Metal compiler.

The app joins the texts below at run time (GGUFMetalSource.library): `code` for every model, the ones with `ternary`
in the name for models with ternary weights, and the ones with `matrix` in the name on GPUs with simdgroup matrices.
CI compiles the same text with the iOS Metal compiler, so a shader that would fail on an iPad fails CI first.

usage: metal_source.py FOLDER OUT.metal [--no-matrix] [--ternary]
       FOLDER holds GGUFMetalSource.swift and GGUFMetalTernary.swift
"""
import os
import re
import sys


def literal(folder, file, name):
    """The value of `static let NAME = \"\"\" ... \"\"\"` (a Swift multi-line string literal)."""
    with open(os.path.join(folder, file), encoding="utf-8") as source:
        text = source.read()
    match = re.search(r'^( *)static let %s = """\n(.*?)\n( *)"""$' % name, text, re.S | re.M)
    if not match:
        sys.exit(f"metal_source.py: no multi-line string `{name}` found in {file}")
    body, indent = match.group(2), match.group(3)
    if "\\" in body:
        # 逆スラッシュ（エスケープ・文字列の埋め込み）があると、Swift の値とここで作る文字列がずれるので止める
        sys.exit(f"metal_source.py: `{name}` has a backslash; teach this script Swift's escapes first")
    lines = []
    for line in body.split("\n"):
        if line.strip() == "":
            lines.append("")
        elif line.startswith(indent):
            lines.append(line[len(indent):])
        else:
            sys.exit(f"metal_source.py: `{name}` has a line indented less than its closing quotes: {line!r}")
    return "\n".join(lines)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    folder, output = args
    matrices, ternary = "--no-matrix" not in sys.argv, "--ternary" in sys.argv
    main_file, ternary_file = "GGUFMetalSource.swift", "GGUFMetalTernary.swift"
    parts = [literal(folder, main_file, "code")]
    if ternary:
        parts.append(literal(folder, ternary_file, "ternaryCode"))
    if matrices:
        parts.append(literal(folder, main_file, "matrixCode"))
    if matrices and ternary:
        parts.append(literal(folder, ternary_file, "ternaryMatrixCode"))
    with open(output, "w", encoding="utf-8") as file:
        file.write("\n".join(parts))


if __name__ == "__main__":
    main()
