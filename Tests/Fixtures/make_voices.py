#!/usr/bin/env python3
"""声を見分けるモデル CAM++ の、もとの ONNX で計算した正解（voices.json）を作る。

    python make_voices.py <3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx> <教室の声の平均 (npy)>

ONNX と平均は Tools/make_voices.py と同じもの。speech-1.wav などの、決めた所の声紋を書く。要るもの: numpy、onnxruntime
"""
import base64
import json
import os
import sys
import wave

import numpy as np
import onnxruntime

HERE = os.path.dirname(os.path.abspath(__file__))
RATE, BINS = 16000, 80
# ファイルの番号、始まり（秒）、長さ（秒）
CLIPS = [(1, 0.5, 3.0), (1, 4.5, 3.0), (2, 0.5, 3.0), (2, 4.0, 3.0), (3, 0.5, 3.0), (3, 4.0, 3.0), (1, 2.0, 1.0), (2, 2.0, 0.5)]


def mel_banks():
    def mel(f):
        return 1127.0 * np.log(1 + f / 700.0)

    low, step = mel(20.0), (mel(RATE / 2) - mel(20.0)) / (BINS + 1)
    f = mel(np.arange(256) * RATE / 512)
    left = low + np.arange(BINS)[:, None] * step
    return np.clip(np.minimum((f - left) / step, (left + 2 * step - f) / step), 0, None)


def spectrogram(x):
    """Kaldi と同じ、80 の高さの対数の分布"""
    count = (len(x) - 400) // 160 + 1
    frames = x[np.arange(400)[None] + 160 * np.arange(count)[:, None]].astype(np.float64)
    frames -= frames.mean(1, keepdims=True)
    frames[:, 1:] -= 0.97 * frames[:, :-1].copy()
    frames[:, 0] *= 0.03
    window = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(400) / 399)) ** 0.85
    power = np.abs(np.fft.rfft(frames * window, 512, axis=1)[:, :256]) ** 2
    result = np.log(np.maximum(power @ mel_banks().T, np.finfo(np.float32).eps))
    return (result - result.mean(0)).astype(np.float32)


def unit(x):
    return x / np.linalg.norm(x)


session = onnxruntime.InferenceSession(sys.argv[1], providers=["CPUExecutionProvider"])
center = np.load(sys.argv[2])
prints = []
for number, start, seconds in CLIPS:
    with wave.open(os.path.join(HERE, f"speech-{number}.wav")) as file:
        assert file.getframerate() == RATE and file.getnchannels() == 1
        sound = np.frombuffer(file.readframes(file.getnframes()), np.int16) / 32768
    sound = sound[int(start * RATE):int((start + seconds) * RATE)]
    result = session.run(None, {session.get_inputs()[0].name: spectrogram(sound)[None]})[0][0]
    value = unit(unit(result) - center).astype("<f4")
    prints.append({"file": number, "start": start, "seconds": seconds, "print": base64.b64encode(value.tobytes()).decode()})
with open(os.path.join(HERE, "voices.json"), "w") as file:
    json.dump(prints, file, indent=1)
values = np.array([np.frombuffer(base64.b64decode(item["print"]), "<f4") for item in prints])
print(np.round(values @ values.T, 2))
