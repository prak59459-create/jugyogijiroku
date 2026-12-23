#!/usr/bin/env python3
"""用語の扱い（決まった書き方に直す、選びやすくした結果を採り入れる、番号に直す、点を付ける）の正解を、公式の Haas-ASR で作る。

    python make_haas_words.py <haas_words.cpp をビルドしたもの> <haas-ja-v1.5-q8_0.gguf>

このフォルダに haas-words.json を書く。文は自分で作ったもので、間違え方は乱数で決める。
"""
import json
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
VOCABULARIES = [
    ["屈折=くっせつ", "光合成=こうごうせい", "葉緑体=ようりょくたい", "DNA=ディーエヌエー,でぃーえぬえー", "三平方の定理=さんへいほうのていり",
     "Python=パイソン", "HTML", "ミトコンドリア", "徳川家光=とくがわいえみつ"],
    ["Haas=ハース"],
    ["有難う=ありがとう", "AI モデル=エーアイモデル", "二酸化炭素=CO2,シーオーツー", "化学反応式", "東京 スカイツリー", "ＷＨＯ=ダブリューエイチオー"],
    ["こうごうせい", "コンピューター", "コンピューター=こんぴゅーたー", "e-mail=イーメール", "3.14=円周率"],
    ["関数=かんすう", "一次関数=いちじかんすう", "二次関数=にじかんすう", "反比例", "比例", "傾き=かたむき", "切片=せっぺん", "平方根=ルート", "因数分解",
     "連立方程式", "三角形", "二等辺三角形=にとうへんさんかくけい", "合同", "相似=そうじ", "円周角=えんしゅうかく", "確率=かくりつ", "標本調査", "変域",
     "放物線=ほうぶつせん", "証明=しょうめい", "素因数分解", "対頂角", "錯角=さっかく", "同位角", "平行四辺形"],
]
SENTENCES = [
    "光が水に入るときに進む向きが変わることを屈折といいます。", "葉緑体の中で光合成が行われて、二酸化炭素が使われます。", "DNAは細胞の核の中にあります。",
    "三平方の定理を使うと、斜辺の長さが求められます。", "Pythonで簡単なプログラムを書いてみましょう。", "HTMLとCSSの違いを説明してください。",
    "ミトコンドリアは呼吸に関わっています。", "徳川家光の時代に鎖国が完成しました。", "Haasはコンピューターの名前ではありません。", "有難うございました、また来週。",
    "AI モデルを使って、画像を分類します。", "化学反応式を書くときは、左右の原子の数をそろえます。", "東京 スカイツリーの高さは六百三十四メートルです。",
    "ＷＨＯの発表では、3.14倍に増えたそうです。", "e-mailで提出しても大丈夫です。", "一次関数の傾きと切片を求めなさい。", "二次関数のグラフは放物線になります。",
    "二等辺三角形の二つの角は等しいので、合同だと証明できます。", "比例と反比例の違いは、テストに出ます。", "円周角は中心角の半分です。", "えーと、確率は、まあ、三分の一ですね。",
    "スーパーハースとグラフとバングラデシュ。", "今日はここまで、宿題は教科書の五十二ページです。",
]
OTHERS = list("あいうおかきくけこさしすせとのはまるーんアイクスト、。?a1") + ["です", "ます", "えーと", "で勝った", "天気"]


def main():
    rng = random.Random(7)

    def pick(text, low, high):
        length = min(len(text), rng.randint(low, high))
        start = rng.randint(0, len(text) - length)
        return start, start + length

    def spell(word):
        written, _, readings = word.partition("=")
        form = rng.choice([written] + [r for r in readings.split(",") if r])
        change = rng.randint(0, 5)
        if change == 0:
            form = "".join(chr(ord(c) + 0x60) if "ぁ" <= c <= "ん" else c for c in form)
        elif change == 1:
            form = "".join(chr(ord(c) + 0xFEE0) if "!" <= c <= "~" else c for c in form)
        elif change == 2:
            form = form.lower()
        elif change == 3 and len(form) > 2:
            form = form[:2] + " " + form[2:]
        return form

    jobs, kinds = [], []

    def ask(*parts):
        jobs.append("\t".join(parts))

    cases = []
    for words in VOCABULARIES:
        case = {"words": words, "format": [], "merge": [], "walk": []}
        ask("vocabulary", *words)
        for _ in range(30):
            text = rng.choice(SENTENCES)
            for _ in range(rng.randint(1, 2)):
                a, b = pick(text, 0, 3)
                text = text[:a] + spell(rng.choice(words)) + text[b:]
            case["format"].append([text])
            ask("format", text)
        for _ in range(60):
            # 同じ文の 1 か所を、ふつうに聞いた時と選びやすくした時で違う形にする
            text = rng.choice(SENTENCES)
            a, b = pick(text, 0, 6)
            word = spell(rng.choice(words))
            heard = list(word)
            for _ in range(rng.randint(0, 3)):
                place = rng.randint(0, len(heard))
                heard[place:place + rng.randint(0, 3)] = [rng.choice(OTHERS)] if rng.random() < 0.6 else []
            if rng.random() < 0.15:
                heard = []
            if rng.random() < 0.3:
                a2, b2 = max(0, a - rng.randint(0, 4)), min(len(text), b + rng.randint(0, 6))
            else:
                a2, b2 = a, b
            plain, boosted = text[:a] + "".join(heard) + text[b:], text[:a2] + word + text[b2:]
            if rng.random() < 0.3:
                c, d = pick(boosted, 0, 2)
                boosted = boosted[:c] + rng.choice(OTHERS) + boosted[d:]
            case["merge"].append([plain, boosted])
            ask("merge", plain, boosted)
        cases.append(case)
    words = sorted({part for case in VOCABULARIES for word in case for part in word.replace("=", ",").split(",")})
    words += ["ｶﾞｸｼｭｳ", "①", "か\u3099くせい", "A4", "産業革命 イギリス", "🎵", "ヴェルサイユ条約", "ﾊﾟｿｺﾝ", "㍍", "x²＋y²", "髙橋", "んー"]
    for word in words:
        ask("forms", word)

    def run(lines):
        out = subprocess.run([sys.argv[1], sys.argv[2]], input="\n".join(lines) + "\n", capture_output=True, text=True, check=True).stdout
        return out.split("\n")[:-1]

    answers = iter(run(jobs))
    for case in cases:
        strength, *case["spellings"] = next(answers).split("\t")
        case["strength"] = float(strength)
        for kind in ["format", "merge"]:
            for item in case[kind]:
                item.append(next(answers))
    forms = {word: [[int(n) for n in form.split(",")] for form in next(answers).split(";")] for word in words}

    # 言葉の途中まで進んだり、別の言葉に移ったりした時の点
    jobs = []
    for case in cases:
        ask("vocabulary", *case["words"])
        own = [form for word in case["words"] for part in word.replace("=", ",").split(",") for form in forms[part]]
        tokens = sorted({token for form in own for token in form})
        for _ in range(6):
            path = []
            while len(path) < 14:
                form = rng.choice(own)
                path += form[:rng.randint(1, len(form))]
                if rng.random() < 0.3:
                    path.append(rng.choice(tokens + [7]))
            shown = sorted(set(rng.sample(tokens, min(5, len(tokens))) + [7]))
            case["walk"].append({"path": path, "shown": shown})
            ask("walk", ",".join(map(str, path)), ",".join(map(str, shown)))
    answers = iter(run(jobs))
    for case in cases:
        next(answers)
        for walk in case["walk"]:
            walk["scores"] = [[float(n) for n in step.split(",")] for step in next(answers).split(";") if step]

    with open(os.path.join(HERE, "haas-words.json"), "w") as f:
        json.dump({"cases": cases, "forms": forms}, f, ensure_ascii=False, separators=(",", ":"))
    merges = [m for case in cases for m in case["merge"]]
    print(os.path.getsize(os.path.join(HERE, "haas-words.json")), "bytes;", "採り入れた", sum(m[2] == m[1] != m[0] for m in merges), "元のまま", sum(m[2] == m[0] != m[1] for m in merges),
          "一部", sum(m[2] not in m[:2] for m in merges), "/", len(merges), "; 直した文", sum(a != b for case in cases for a, b in case["format"]))


if __name__ == "__main__":
    main()
