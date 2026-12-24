#!/usr/bin/env python3
"""先生の声を追うための声紋のモデル ReDimNet2-B6 の、もとのプログラムで計算した正解（focus.json）を作る。

    python make_focus.py <haas-asr のフォルダ> <Haas-ja-v1.5.nemo>

haas-asr は https://github.com/third-intelligence/haas-asr（Apache License 2.0）。中の ReDimNet2 は Palabra.ai のもの（MIT License）。
speech-1.wav などの、決めた所の声紋を書く。要るもの: numpy、torch、pyyaml
"""
import base64
import io
import json
import os
import sys
import tarfile
import types
import wave

import numpy as np
import torch
import yaml

sys.dont_write_bytecode = True
# 声紋に関係のない所は読み込まない
package = types.ModuleType("haas_asr")
package.__path__ = [os.path.join(sys.argv[1], "src", "haas_asr")]
sys.modules["haas_asr"] = package
from haas_asr._redimnet2 import redimnet2  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
RATE = 16000
# ファイルの番号、始まり（秒）、長さ（秒）
CLIPS = [(1, 0.5, 2.0), (2, 0.5, 1.5), (3, 4.0, 1.0)]

with tarfile.open(sys.argv[2]) as archive:
    names = archive.getnames()
    settings = yaml.safe_load(archive.extractfile(next(name for name in names if name.endswith("model_config.yaml"))).read())
    state = torch.load(io.BytesIO(archive.extractfile(next(name for name in names if name.endswith(".ckpt"))).read()), map_location="cpu", weights_only=True)


def find(value, key):
    """設定のどこかにある key の値"""
    if isinstance(value, dict):
        if key in value:
            return value[key]
        value = list(value.values())
    if isinstance(value, list):
        return next((found for item in value if (found := find(item, key)) is not None), None)
    return None


root = "speaker_embedder.net."
net = redimnet2.ReDimNet2Wrap(**find(settings, "speaker_condition")["embedder"])
net.load_state_dict({key[len(root):]: value.float() for key, value in state.items() if key.startswith(root)}, strict=False)
net.eval()
prints = []
for number, start, seconds in CLIPS:
    with wave.open(os.path.join(HERE, f"speech-{number}.wav")) as file:
        assert file.getframerate() == RATE and file.getnchannels() == 1
        sound = np.frombuffer(file.readframes(file.getnframes()), np.int16).astype(np.float32) / 32768
    with torch.no_grad():
        result = net(torch.from_numpy(sound[int(start * RATE):int((start + seconds) * RATE)])[None])[0].numpy()
    value = (result / np.linalg.norm(result)).astype("<f4")
    prints.append({"file": number, "start": start, "seconds": seconds, "print": base64.b64encode(value.tobytes()).decode()})
with open(os.path.join(HERE, "focus.json"), "w") as file:
    json.dump(prints, file, indent=1)
values = np.array([np.frombuffer(base64.b64decode(item["print"]), "<f4") for item in prints])
print(np.round(values @ values.T, 2))
