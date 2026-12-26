"""画面の試験に使うデータを作る。使い方: python3 demo.py <アプリのデータのフォルダ>"""

import json
import math
import shutil
import struct
import sys
from datetime import datetime, timedelta
from pathlib import Path

root = Path(sys.argv[1])
documents = root / "Documents"
data = root / "Library/Application Support/Minutes"
now = datetime.now()
today = now.date()

# 初めて開いた時に GitHub から受け取るファイル。通信の速さで試験の結果が変わらないよう、先に入れておく。
(data / "Parts").mkdir(parents=True, exist_ok=True)
parts = Path(__file__).parent.parent / "Parts"
for file in [parts / name for name in ["kana.dictionary", "voices.gguf", "focus.gguf"]] + sorted(parts.glob("font-*.ttf")):
    shutil.copy(file, data / "Parts" / file.name)


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(value if isinstance(value, str) else json.dumps(value, ensure_ascii=False))


# 今が3時間目になる時間割
minute = min(max(now.hour * 60 + now.minute, 150), 1230)
periods = [{"number": n, "start": minute - 20 + (n - 3) * 60, "end": minute + 30 + (n - 3) * 60} for n in range(1, 7)]
subjects = {str(n + 1): name for n, name in enumerate(["国語", "理科", "数学", "英語", "社会", "情報・専門"])}
# 遅いシミュレーターでは、操作の間に画面が暗くなってしまう
write(data / "settings.json", {"timetable": {"periods": periods, "subjects": {str(day): subjects for day in range(1, 8)}}, "dimsWhenIdle": False})

BODY = f"""## 要点

- 光はまっすぐ進む。これを光の直進という。[02:40]
- 入射角と反射角は等しい（**反射の法則**）。角度は法線から測る。[05:30][07:15]
- でこぼこした面では乱反射が起き、どこから見ても物が見える。[09:28]
- 入射角を大きくすると、光が外に出ずに全部反射する。これが全反射。[33:20]
- 入射角は面から測らない（テストで間違えた）

## 授業の流れ

光が物に当たって目に届く仕組みから始め、鏡で反射の法則を確かめた。次に水と空気の境目で起きる屈折を班で実験し、最後に全反射と光ファイバーの話をした。[01:10][13:10]

## 公式・法則

1. 入射角 = 反射角
2. 空気から水: 屈折角 < 入射角
3. 水から空気: 屈折角 > 入射角

## 質疑応答

- Q: でこぼこした物でも同じ角度で反射するんですか。[09:20]
  - A: 一つ一つの光は法則どおり。面の向きがばらばらなので、いろいろな方向に反射する。[09:28]

## 宿題

- [ ] ワークの24ページから26ページ（期限: {today + timedelta(days=6)}）
- [ ] 実験レポート（期限: {today + timedelta(days=1)}）

## テスト範囲

- 教科書の98ページから149ページ。[45:10]

## 次回

- 凸レンズ。定規を持ってくる。[47:00]

## AIの補足

- 全反射が始まる角度を臨界角といい、水から空気では約49度になる。
- 光ファイバーは、内側と外側で屈折率の違うガラスを使っている。

## 自分のメモ

班の実験は60度のとき35度だった。"""


def front(id, day, period, subject, title, body):
    return f'---\nid: {id}\ndate: {day}\nperiod: {period}\nsubject: "{subject}"\ntitle: "{title}"\n---\n\n{body}\n'


def key(text):
    value = 0xCBF29CE484222325
    for byte in text.encode():
        value = ((value ^ byte) * 0x100000001B3) % 2**64
    return f"{value:016x}"


yesterday = today - timedelta(days=1)
write(documents / f"Minutes/{today}_2限_理科_science1.md", front("science1", today, 2, "理科", "光の性質", BODY))
write(documents / f"Minutes/{yesterday}_1限_社会_history1.md", front("history1", yesterday, 1, "社会", "墾田永年私財法と荘園", "## 要点\n\n- 743年に墾田永年私財法が出た。[28:40]"))

own = ["- 入射角は面から測らない（テストで間違えた）", "班の実験は60度のとき35度だった。", "## 自分のメモ"]
write(data / "AI/science1.json", [line.strip() for line in BODY.split("\n") if line.strip() and line.strip() not in own])

homework = {}
for text, days in [("ワークの24ページから26ページ", 6), ("実験レポート", 1)]:
    homework[f"science1-hw-{key(text)}"] = {"minutesId": "science1", "subject": "理科", "text": text, "due": str(today + timedelta(days=days)), "done": False}
homework["english1"] = {"subject": "英語", "text": "単語テストの直し", "due": str(today - timedelta(days=1)), "done": False}
write(data / "homework.json", homework)

# 勉強のカード。前に答えたもの、間違えたもの、まだ答えていないもの
cards = {}
for n, (front, meaning) in enumerate([("光の直進", "光がまっすぐ進むこと"), ("乱反射", "いろいろな方向に反射すること"), ("屈折", "光が境目で折れ曲がること"),
                                      ("全反射", "光が外に出ずに全部反射すること"), ("法線", "面に垂直な線")]):
    answered = {"due": str(today), "interval": 1, "reviews": 1} if n < 2 else {"interval": 0, "reviews": 0}
    cards[f"science1-card-demo{n}"] = {"id": f"science1-card-demo{n}", "minutesId": "science1", "subject": "理科", "front": front, "back": meaning,
                                       "isEnglish": False, "ease": 2.5, "mistakes": 0, "isWrong": n == 1, **answered}
results = [{"date": str(yesterday), "subject": "理科", "total": 10, "correct": 7}, {"date": str(yesterday), "subject": "英語", "total": 10, "correct": 4}]
write(data / "study.json", {"cards": cards, "results": results, "plans": []})

# 録音と文字起こし
utterances = [
    (0, "teacher", "はい、じゃあ始めます。今日は教科書の142ページ、光の性質に入ります。"),
    (70, "teacher", "まず、みんな物が見えるのはなぜでしょう。暗い部屋だと見えないよね。物が見えるのは、光源から出た光が物に当たって、反射した光が目に入るからです。"),
    (160, "teacher", "で、光はまっすぐ進みます。これを光の直進と言います。ここはテストに出すので線を引いておいてください。"),
    (245, "teacher", "じゃあ鏡に光を当てるとどうなるか、前で実験しますね。入ってくる光を入射光、はね返った光を反射光と言います。"),
    (330, "teacher", "鏡の面に垂直な線を法線と言います。よく間違えるのは、鏡の面からの角度を測っちゃう人。面からじゃなくて法線からですからね。"),
    (435, "teacher", "はい、測ってみると、入射角が30度のとき反射角も30度、45度のときは45度。つまり入射角と反射角は等しい。これを反射の法則と言います。"),
    (560, "student", "先生、でこぼこした物でも同じ角度で反射するんですか。"),
    (568, "teacher", "いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"),
    (600, "teacher", "ただ、面の向きがばらばらなので、いろんな方向に反射する。これを乱反射と言います。だから、どこから見ても物が見えるんです。"),
    (700, "teacher", "じゃあ次、屈折。水の入ったコップにストローを入れると、曲がって見えるよね。光が空気から水みたいに違う物質に斜めに進むとき、境目で折れ曲がります。"),
    (790, "teacher", "空気から水に入るときは、屈折角は入射角より小さくなります。これは班で実験してもらいます。半円形レンズを使って、入射角を10度ずつ変えて屈折角を記録してください。"),
    (1860, "teacher", "はい、結果を見ていきます。入射角30度のとき屈折角はだいたい19度、60度のときは35度くらいになった班が多いですね。"),
    (2000, "teacher", "水から空気に出るとき、入射角を大きくしていくと、全部反射します。これが全反射です。"),
    (2170, "student", "光ファイバーって何に使うんですか。"),
    (2176, "teacher", "インターネットの回線とか、病院の内視鏡とかですね。細いガラスの中を全反射しながら光が進むので、遠くまで届きます。"),
    (2460, "teacher", "じゃあまとめます。光の直進、反射の法則、屈折、全反射。この4つは必ず覚えてください。"),
    (2610, "teacher", "宿題です。ワークの24ページから26ページ、来週の授業までにやってきてください。あと実験レポート、これは明日までに出してください。"),
    (2710, "teacher", "中間テストの範囲は、植物の単元の最初から今日やった光の性質まで、教科書でいうと98ページから149ページです。"),
    (2820, "teacher", "次回は凸レンズをやります。定規を持ってきてください。はい、終わります。"),
]
start = datetime(now.year, now.month, now.day).timestamp() - 978307200


def recording(name, lesson, lines, seconds):
    folder = documents / "Recordings" / name
    write(folder / "lesson.json", {"startedAt": start, "duration": seconds, "marks": [], "speakerChanges": [], **lesson})
    # 声で見分けた後の形。質問した生徒は、1 人ずつ違う人にする
    students = [n for n, (_, who, _) in enumerate(lines) if who == "student"]
    write(folder / "transcript.json", {"complete": bool(lines), "utterances": [
        {"id": f"00000000-0000-0000-0000-{n:012d}", "start": at, "end": at + 15, "speaker": who, "text": text,
         "voice": students.index(n) + 1 if n in students else 0} for n, (at, who, text) in enumerate(lines)]})
    samples = b"".join(struct.pack("<h", int(3000 * math.sin(n * 440 * 2 * math.pi / 16000))) for n in range(int(seconds) * 16000))
    header = b"caff" + struct.pack(">HH", 1, 0) + b"desc" + struct.pack(">qd4sIIIII", 32, 16000.0, b"lpcm", 2, 2, 1, 1, 16)
    (folder / "audio.caf").write_bytes(header + b"data" + struct.pack(">qI", -1, 0) + samples)


recording("science", {"id": "science1", "date": str(today), "period": 2, "subject": "理科", "stage": "summarized",
                      "marks": [160, {"time": 2710, "kind": "exam"}]}, utterances, 60)
write(documents / "Recordings/science/thinking.txt", """1. 宿題と期限（1件ずつ。なければ「なし」）
- ワークの24ページから26ページ。来週の授業まで。
- 実験レポート。明日まで。
2. 次回の内容
凸レンズ。定規がいる。
3. 生徒が先生に聞いたこと
でこぼこした物でも同じ角度で反射するか → 面の向きがばらばらなので、いろいろな方向に反射する。
4. 特に大事なこと
**入射角と反射角は等しい。** 角度は面からではなく、法線から測る。""")
# 録音中に落ちた授業。続きから録れる時刻が残っている。
recording("crashed", {"id": "crashed1", "date": str(today), "period": 1, "subject": "国語", "stage": "recording", "autoStopAt": start + 3 * 86400}, [], 5)
