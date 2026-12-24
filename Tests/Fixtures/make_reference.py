"""議事録を書くモデルの正解（lfm3.json・bonsai.json）を、llama.cpp で作る。

使い方: python3 make_reference.py モデル.gguf 元.json 保存先.json [単語の数]
元.json の texts の text と prompt を使い、単語の番号と続きを書き直す。
llama-tokenize と llama-server のある場所を、環境変数 LLAMA_BIN に入れておく。
Ternary Bonsai は、PrismML の llama.cpp（prism ブランチ）でないと読めない。
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.request

model, source, output = sys.argv[1:4]
count = int(sys.argv[4]) if len(sys.argv) > 4 else 9
tools, port = os.environ["LLAMA_BIN"], 8097


def tokens(text):
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", newline="") as file:
        file.write(text)
        file.flush()
        result = subprocess.run([f"{tools}/llama-tokenize", "-m", model, "-f", file.name, "--ids", "--no-bos", "--log-disable"],
                                capture_output=True, text=True, check=True)
    return json.loads(result.stdout.strip().split("\n")[-1])


def complete(prompt):
    body = dict(prompt=prompt, n_predict=1, temperature=0, n_probs=2, cache_prompt=True)
    request = urllib.request.Request(f"http://127.0.0.1:{port}/completion", json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(request, timeout=600))["completion_probabilities"][0]


with open(source, encoding="utf-8") as file:
    data = json.load(file)
data["texts"] = [dict(text=item["text"], tokens=tokens(item["text"])) for item in data["texts"]]
data["promptTokens"] = tokens(data["prompt"])
data["next"] = []
server = subprocess.Popen([f"{tools}/llama-server", "-m", model, "--port", str(port), "-c", "512", "--log-disable"])
try:
    for _ in range(300):
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=5)
            break
        except OSError:
            time.sleep(1)
    for _ in range(count):
        step = complete(data["promptTokens"] + data["next"])
        first, second = [item["logprob"] for item in step["top_logprobs"][:2]]
        # 差が小さい所は、計算のわずかな違いで入れ替わる
        print(repr(step["token"]), f"2 番目との差 {first - second:.2f}")
        data["next"].append(step["id"])
finally:
    server.terminate()
with open(output, "w", encoding="utf-8") as file:
    json.dump(data, file, ensure_ascii=False)
