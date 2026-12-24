#!/usr/bin/env python3
"""アプリのキーボードが使う、かな漢字変換の辞書 (kana.dictionary) を作る。

元のデータは Mozc の src/data/dictionary_oss（Debian の mozc のソースにも入っている）。
使い方: python3 make_dictionary.py <dictionary_oss のフォルダ> <書き出すファイル>
同じ読みの中で先に出したい語は、隣の school_words.txt に書く。

読みは木（根から 1 文字ずつたどる）、その先に単語の並び、最後に品詞どうしのつながりやすさの表を置く。
読む側は Minutes.swiftpm/Sources/Typing/KanaDictionary.swift。整数はすべてリトルエンディアン。
"""

import struct
import sys
from collections import Counter
from pathlib import Path

import numpy as np

MAGIC = b"MJD1"
UNIT = 60  # 重みの 1 目盛り
LONGEST = 18
SYMBOLS = "ー・、。？！「」（）…〜0123456789"
FAVOR = 14 * UNIT  # 授業でよく使う語を先に出すために引く重み


def code(char):
    """読みの 1 文字を 1 バイトにする。使わない文字は 0"""
    if "ぁ" <= char <= "ゖ":
        return ord(char) - 0x3040
    return 0x60 + SYMBOLS.index(char) if char in SYMBOLS else 0


def katakana(text):
    return "".join(chr(ord(c) + 0x60) if "ぁ" <= c <= "ゖ" else c for c in text)


def load(folder):
    words = {}
    for path in sorted(folder.glob("dictionary0*.txt")):
        for line in path.read_text(encoding="utf-8").splitlines():
            reading, left, right, cost, surface = line.split("\t")[:5]
            if len(reading) > LONGEST or not all(map(code, reading)):
                continue
            key = (int(left), int(right), surface)
            found = words.setdefault(reading, {})
            found[key] = min(int(cost), found.get(key, 1 << 30))
    return words


def favor(words, types, file):
    """授業でよく使う語を、同じ読みのほかの語より出やすくする。辞書にない語は名詞として足す"""
    noun = types.index("名詞,一般,*,*,*,*,*")
    for line in file.read_text(encoding="utf-8").splitlines():
        surface, reading = line.split()[:2]
        entries = words.setdefault(reading, {})
        found = [key for key in entries if key[2] == surface]
        if not found:
            found = [(noun, noun, surface)]
            entries[found[0]] = min(entries.values(), default=4_000)
        for key in found:
            entries[key] = max(0, entries[key] - FAVOR * line.count("!") - FAVOR)


def add_symbols(words, types):
    """元の辞書では別の仕組みで扱っている、数字と記号"""
    number = types.index("名詞,数,アラビア数字,*,*,*,*")
    names = {"、": "記号,読点", "。": "記号,句点", "「": "記号,括弧開", "（": "記号,括弧開", "」": "記号,括弧閉", "）": "記号,括弧閉"}
    general = next(i for i, name in enumerate(types) if name.startswith("記号,一般"))
    for char in SYMBOLS[1:]:
        kind = next((i for i, name in enumerate(types) if char in names and name.startswith(names[char])), general)
        if char.isdigit():
            kind = number
        words.setdefault(char, {}).setdefault((kind, kind, char), 0)


def kind(name):
    """文節の切れ目に使う。0: 前に付く、1: 新しい文節を始める、2: 次に付く"""
    part, detail = name.split(",")[:2]
    if part == "接頭詞":
        return 2
    if part in ("助詞", "助動詞", "記号", "BOS/EOS") or detail in ("接尾", "非自立", "接尾可能", "数", "接続助詞的"):
        return 0
    return 1


def entry(reading, surface, cost, pair, last):
    if surface == reading:
        head, tail = "", 14
    elif surface == katakana(reading):
        head, tail = "", 15
    else:
        tail = 0
        while tail < min(13, len(reading) - 1, len(surface) - 1) and reading[-1 - tail] == surface[-1 - tail]:
            tail += 1
        head = surface[: len(surface) - tail]
    units = head.encode("utf-16-le")
    count = len(units) // 2
    data = bytes([(0x80 if last else 0) | min(count, 7) << 4 | tail])
    data += bytes([pair]) if pair < 255 else bytes([255]) + struct.pack("<H", pair)
    data += bytes([min(255, round(cost / UNIT))])
    return data + (bytes([count]) if count >= 7 else b"") + units


def main():
    folder, output = Path(sys.argv[1]), Path(sys.argv[2])
    types = [line.split(" ", 1)[1] for line in (folder / "id.def").read_text(encoding="utf-8").splitlines()]
    words = load(folder)
    favor(words, types, Path(__file__).with_name("school_words.txt"))
    add_symbols(words, types)

    # 木を浅い順に並べる。1 つの節の子は続けて並ぶ。
    level, nodes = [("", sorted(words))], []
    labels, counts, terminal, order = bytearray([0]), bytearray(), [False], []
    while level:
        following = []
        for prefix, readings in level:
            depth = len(prefix)
            groups = {}
            for reading in readings:
                if len(reading) > depth:
                    groups.setdefault(code(reading[depth]), []).append(reading)
            counts.append(len(groups))
            for label in sorted(groups):
                child = groups[label][0][: depth + 1]
                labels.append(label)
                terminal.append(child in words)
                if child in words:
                    order.append(child)
                following.append((child, groups[label]))
        level = following
    total = len(labels)
    starts, first = [], 1
    for index in range(total):
        if index % 16 == 0:
            starts.append(first)
        first += counts[index]
    bits, ranks, rank = [], [], 0
    for base in range(0, total, 64):
        word = sum(1 << i for i, found in enumerate(terminal[base : base + 64]) if found)
        bits.append(word)
        ranks.append(rank)
        rank += word.bit_count()

    usage = Counter((left, right) for found in words.values() for left, right, _ in found)
    pairs = [pair for pair, _ in usage.most_common()]
    pair_index = {pair: i for i, pair in enumerate(pairs)}
    lists, list_starts = bytearray(), []
    for index, reading in enumerate(order):
        if index % 8 == 0:
            list_starts.append(len(lists))
        found = sorted(words[reading].items(), key=lambda item: item[1])
        for i, ((left, right, surface), cost) in enumerate(found):
            lists += entry(reading, surface, cost, pair_index[left, right], i == len(found) - 1)

    costs = np.fromfile(folder / "connection_single_column.txt", dtype=np.int32, sep="\n")
    size = int(costs[0])
    table = np.clip(np.round(costs[1:].reshape(size, size) / UNIT), 0, 255).astype(np.uint8)
    # 同じ行と同じ列は 1 つにまとめる
    table, rows = np.unique(table, axis=0, return_inverse=True)
    table, columns = np.unique(table, axis=1, return_inverse=True)

    sections = [
        bytes(labels), bytes(counts), np.array(starts, "<u4").tobytes(), np.array(bits, "<u8").tobytes(), np.array(ranks, "<u4").tobytes(),
        np.array(list_starts, "<u4").tobytes(), bytes(lists), np.array(pairs, "<u2").tobytes(), np.array(rows, "<u2").tobytes(),
        np.array(columns, "<u2").tobytes(), bytes(map(kind, types)), table.tobytes(),
    ]
    # 数や、辞書にない語に付ける品詞
    named = [types.index(name + ",*" * (7 - name.count(",") - 1)) for name in ("名詞,一般", "名詞,数,アラビア数字")]
    named.append(next(i for i, name in enumerate(types) if name.startswith("名詞,数,漢数字") and (i, i) in pair_index))
    numbers = [total, table.shape[1], *(pair_index[i, i] for i in named)]
    header = 4 + 4 * (len(sections) + len(numbers))
    offsets, position = [], (header + 7) // 8 * 8
    for section in sections:
        offsets.append(position)
        position = (position + len(section) + 7) // 8 * 8
    data = bytearray(position)
    data[:header] = MAGIC + struct.pack(f"<{len(sections) + len(numbers)}I", *offsets, *numbers)
    for offset, section in zip(offsets, sections):
        data[offset : offset + len(section)] = section
    output.write_bytes(data)
    print(f"読み {len(order)}、単語 {sum(map(len, words.values()))}、節 {total}、品詞の組 {len(pairs)}、表 {table.shape}、{len(data) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
