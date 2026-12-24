#!/usr/bin/env python3
"""録音の音量をそろえ、部屋の響きを弱めた時の、音の高さの分布の正解を作る。

    python make_haas_clean.py

make_tiny_haas.py が書いた tiny-haas.gguf と tiny-haas.json を読み、tiny-haas.json に "clean" を足す。gguf パッケージと NumPy を使う。
アプリ（HaasEcho.swift）は連立方程式を周波数でまとめて解くが、ここでは 1 つずつ、倍の精度で解く。
"""
import base64
import json
import os

import gguf
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TAPS, DELAY, ROUNDS, QUIET, DAMPING, SOFTEST = 40, 3, 2, 0.01, 0.001, 3e-7


def spectrum(samples, window):
    """周波数 × コマの複素数"""
    signal = np.pad(np.append(samples[0], samples[1:] - 0.97 * samples[:-1]), len(window) // 2)
    pieces = np.lib.stride_tricks.sliding_window_view(signal, len(window))[::160][:len(samples) // 160]
    return np.fft.rfft(np.pad(pieces * window, ((0, 0), (56, 56))), axis=1).T


def weaken(heard):
    """前の音から予想できる、長く残った響きを引く"""
    result = np.empty_like(heard)
    for line, now in enumerate(heard):
        before = np.array([np.append(np.zeros(DELAY + tap, now.dtype), now)[:len(now)] for tap in range(TAPS)])
        clear = now
        for _ in range(ROUNDS):
            power = np.abs(clear) ** 2
            weighted = before / (power + QUIET * power.mean() + 1e-20)
            matrix = weighted @ before.conj().T
            matrix += np.eye(TAPS) * (np.trace(matrix).real / TAPS * DAMPING + 1e-20)
            clear = now - np.linalg.solve(matrix, weighted @ now.conj()).conj() @ before
        result[line] = clear
    return result


def main():
    tensors = {tensor.name: np.asarray(tensor.data, np.float64) for tensor in gguf.GGUFReader(os.path.join(HERE, "tiny-haas.gguf")).tensors if "featurizer" in tensor.name}
    window = tensors["preprocessor.featurizer.window"].reshape(-1)
    bank = tensors["preprocessor.featurizer.fb"].reshape(-1, 257)
    path = os.path.join(HERE, "tiny-haas.json")
    with open(path) as f:
        reference = json.load(f)
    samples = np.frombuffer(base64.b64decode(reference["audio"]), "<i2") / 32768
    energies = bank @ np.abs(weaken(spectrum(samples, window))) ** 2
    loudness = np.sort(energies.sum(0))
    loudness = max(loudness[(len(loudness) - 1) * 4 // 5], loudness[-1] / 40)
    mel = np.log(energies + SOFTEST * loudness)
    mel = (mel - mel.mean(1, keepdims=True)) / (mel.std(1, ddof=1, keepdims=True) + 1e-5)
    reference["clean"] = base64.b64encode(mel.T.astype("<f4").tobytes()).decode()
    with open(path, "w") as f:
        json.dump(reference, f)


if __name__ == "__main__":
    main()
