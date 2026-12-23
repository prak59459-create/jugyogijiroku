"""画面の試験で、Groq の代わりに返事をする。

無料の枠と同じように、長すぎるものは断り、続けて頼まれた時は待たせる。
途中の表示を見られるように、本物よりずっとゆっくり書く。

usage: sudo python3 groq_server.py 証明書 鍵 [ポート]
"""

import json
import math
import re
import ssl
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = "gsktest1"
# 1 分に送れるトークン数
LIMIT = 8000
# 1 字のトークン数。試験の授業は短いので、本物より多く数えて、長い授業と同じことを起こす。
DENSITY = 2.4
# 返事を終えてから、次を受け付けるまでの秒数
REST = 12

MINUTES = {
    "要点": """- 物が見えるのは、光源の光が物に当たり、反射した光が目に入るから。[01:10]
- 光はまっすぐ進む。これを**光の直進**という。[02:40]
- 入射角と反射角は等しい（**反射の法則**）。角度は法線から測る。[07:15]
- 水から空気に出る時、入射角を大きくすると全部反射する（**全反射**）。[33:20]""",
    "授業の流れ": "物が見える理由から始め、鏡を使って反射の法則を確かめた。次に、班で屈折の角度を測る実験をした。最後に、全反射と光ファイバーの話をした。",
    "重要語句": "- 法線: 鏡の面に垂直な線\n- 乱反射: でこぼこした面で、いろいろな方向に反射すること",
    "実験・観察": "- 半円形レンズを使い、入射角を10度ずつ変えて屈折角を測った。[13:10]",
    "公式・法則": "- 入射角 = 反射角",
    "質疑応答": "- Q: でこぼこした物でも同じ角度で反射するか\n  - A: 一つ一つの光は、反射の法則どおりに反射する。[09:28]",
    "テスト範囲": "- 教科書の98ページから149ページ。[45:10]",
    "次回": "- 凸レンズ。定規を持ってくる。[47:00]",
    "AIの補足": "- 全反射が始まる角度を臨界角といい、水から空気では約49度になる。",
    "題名": "光の性質",
}


def notes(text):
    """分けて読む時の返事。文字起こしの行の初めの文を、短すぎるものを除いて書き出す。"""
    lines = re.findall(r"^\[(\d+:\d+)\] (?:\S+: )?(.+?。)", text, re.M)
    thinking = "この部分に出てきた内容、質問、宿題を、話の順に拾う。時刻は、文字起こしのものをそのまま付ける。"
    return thinking, "\n".join(f"- {line} [{at}]" for at, line in lines if len(line) > 12)


def minutes(text):
    """議事録を書く時の返事。頼まれた見出しを、順に書く。"""
    homework = re.findall(r"^- 宿題（期限: ([-\d]+)）: (.+)", text, re.M)
    parts = {**MINUTES, "宿題": "\n".join(f"- [ ] {what}（期限: {due}）" for due, what in homework) or "なし"}
    thinking = "メモを初めから読み直し、宿題と期限を確かめる。\n" + "".join(f"- {what}。{due} まで。\n" for due, what in homework)
    thinking += "生徒の質問は2つ。どちらにも、先生が答えている。\n特に大事なのは、直進、反射の法則、屈折、全反射の4つ。"
    return thinking, "\n\n".join(f"## {name}\n\n{parts.get(name, 'なし')}" for name in re.findall(r"^## (.+)", text, re.M))


class Groq(BaseHTTPRequestHandler):
    ready = 0.0

    def do_GET(self):
        self.refuse(404, "Not found")

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.headers["Authorization"] != f"Bearer {KEY}":
            return self.refuse(401, "Invalid API Key")
        texts = [message["content"] for message in request["messages"]]
        # 本物は、前の返事と同じ長さを書くとみて足す。前の返事が、頼まれた長さより長かったことにする。
        requested = int(sum(map(len, texts)) * DENSITY) + request["max_completion_tokens"]
        if requested > LIMIT:
            return self.refuse(413, f"Request too large for model `{request['model']}` on tokens per minute (TPM): Limit {LIMIT}, Requested {requested}, please reduce your message size and try again.")
        wait = math.ceil(Groq.ready - time.time())
        if wait > 0:
            return self.refuse(429, f"Rate limit reached on tokens per minute (TPM). Please try again in {wait}s.", wait)

        thinking, answer = (minutes if "## 要点" in texts[-1] else notes)(texts[-1])
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for name, text in [("reasoning", thinking), ("content", answer)]:
            for start in range(0, len(text), 3):
                self.send({name: text[start:start + 3]})
                time.sleep(0.1)
        self.send({}, "stop")
        self.wfile.write(b"data: [DONE]\n\n")
        Groq.ready = time.time() + REST

    def send(self, delta, reason=None):
        chunk = {"choices": [{"index": 0, "delta": delta, "finish_reason": reason}]}
        self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
        self.wfile.flush()

    def refuse(self, status, message, wait=None):
        self.log_message("%s", message)
        body = json.dumps({"error": {"message": message}}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        if wait:
            self.send_header("retry-after", str(wait))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(sys.argv[1], sys.argv[2])
    server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[3]) if len(sys.argv) > 3 else 443), Groq)
    # つなぐ途中で止まった相手がいても、ほかの相手を待たせない
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    server.serve_forever()
