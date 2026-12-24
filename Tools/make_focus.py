"""先生の声だけを追うために使う声紋のモデル ReDimNet2-B6 を、アプリに入れる GGUF に作り直す。

使い方: python3 make_focus.py <Haas-ja-v1.5.nemo> <出力する GGUF>

もとは Palabra.ai の ReDimNet2（MIT License）。文字起こしのモデル Haas-ja-v1.5 は、これで作った声紋を渡すと、その人の声を追って聞き取る。
重みは https://huggingface.co/third-intelligence/Haas-ja-v1.5 の .nemo に入っているものを使う。
要るもの: numpy、torch、gguf
"""

import io
import sys
import tarfile

import gguf
import numpy as np
import torch

source, target = sys.argv[1:3]
with tarfile.open(source) as archive:
    state = torch.load(io.BytesIO(archive.extractfile("./model_weights.ckpt").read()), map_location="cpu", weights_only=True)
root = "speaker_embedder.net."
weights = {key[len(root):]: value.double().numpy() for key, value in state.items() if key.startswith(root)}
tensors = {}


def norm(name, epsilon):
    """学習で決まった平均とばらつきでそろえる計算を、掛ける値と足す値にする"""
    scale = weights[name + ".weight"] / np.sqrt(weights[name + ".running_var"] + epsilon)
    return scale, weights[name + ".bias"] - weights[name + ".running_mean"] * scale


def put(name, value):
    # 0 とみなしてよい、とても小さな値は、8 ビットにする時にあふれる
    tensors[name] = np.where(np.abs(value) < 1e-20, 0, value).astype(np.float32)


def matrix(name, key, scale=1.0, shift=0.0):
    """掛ける行列と足す値。すぐ後でそろえる時は、その計算も含める。"""
    weight = weights[key + ".weight"]
    put(name + ".weight", (weight.reshape(len(weight), -1).T * scale).T)
    put(name + ".bias", weights[key + ".bias"] * scale + shift)


def layer_norm(name, key):
    put(name + ".scale", weights[key + ".weight"])
    put(name + ".shift", weights[key + ".bias"])


def mixture(name, key):
    """それまでの段の結果を合わせる割合"""
    value = weights[key][0, :, :, 0]
    value = np.exp(value - value.max(0))
    put(name, value / value.sum(0))


matrix("stem", "backbone.stem.0")
layer_norm("stem.norm", "backbone.stem.1")
layer_norm("stem.group", "backbone.stem_gnorm")
blocks, widths, hidden = [], [], []
for stage in range(6):
    old, new = f"backbone.stage{stage}.", f"{stage}."
    if stage > 0:
        mixture(new + "mixture", old + "0.w")
    matrix(new + "enter", old + "2")
    index = 3
    while old + f"{index}.conv_block.conv1.weight" in weights:
        part, name = old + f"{index}.conv_block.", new + f"{index - 3}."
        for number in (1, 2):
            put(name + f"taps{number}", weights[part + f"conv{number}.weight"].reshape(-1, 9))
        matrix(name + "mix1", part + "conv1pw")
        scale, shift = norm(part + "bn1", 1e-5)
        put(name + "norm.scale", scale)
        put(name + "norm.shift", shift)
        matrix(name + "mix2", part + "conv2pw", *norm(part + "bn2", 1e-5))
        index += 1
    blocks.append(index - 3)
    widths.append(len(weights[old + "2.weight"]))
    if old + f"{index}.0.weight" in weights:
        matrix(new + "leave", old + f"{index}.0", *norm(old + f"{index}.1", 1e-6))
        index += 1
    # 周波数とチャンネルを 1 列にまとめて、時刻の向きに見る所
    index += 1
    part = old + f"{index}."
    matrix(new + "narrow", part + "red_dim_conv.0")
    layer_norm(new + "narrow.norm", part + "red_dim_conv.1")
    hidden.append(len(weights[part + "red_dim_conv.0.weight"]))
    for number in range(4):
        # 前後を混ぜて、そろえる
        scale, shift = norm(part + f"tcm.{number}.norm", 1e-5)
        taps, bias = weights[part + f"tcm.{number}.dwconvs.0.weight"][:, 0], weights[part + f"tcm.{number}.dwconvs.0.bias"]
        put(new + f"time{number}.taps", taps * scale[:, None])
        put(new + f"time{number}.shift", bias * scale + shift)
        matrix(new + f"time{number}.mix", part + f"tcm.{number}.pwconv1")
    part += "tcm.4."
    for name, key in [("query", "q_proj"), ("key", "k_proj"), ("value", "v_proj"), ("gather", "out_proj")]:
        matrix(new + name, part + "attention." + key)
    layer_norm(new + "norm1", part + "layer_norm")
    matrix(new + "feed1", part + "feed_forward.intermediate_dense")
    matrix(new + "feed2", part + "feed_forward.output_dense")
    layer_norm(new + "norm2", part + "final_layer_norm")
    matrix(new + "widen", old + f"{index}.exp_dim_conv")
    layer_norm(new + "group", old + f"{index + 2}")
mixture("mixture", "backbone.fin_wght1d.w")
matrix("head", "backbone.head")
# 平均と散らばりは時刻によらないので、分けておくと 1 回の計算で済む
for name, value in zip(["values", "mean", "spread"], np.split(weights["pool.linear1.weight"][:, :, 0], 3, 1)):
    put(f"pool.{name}.weight", value)
put("pool.bias", weights["pool.linear1.bias"])
matrix("pool.leave", "pool.linear2")
scale, shift = norm("bn", 1e-5)
put("dense.weight", weights["linear.weight"] * scale)
put("dense.bias", weights["linear.bias"] + weights["linear.weight"] @ shift)
put("filters", weights["spec.torchfbank.2.melbanks_pt"][:, :, 0])

writer = gguf.GGUFWriter(target, "redimnet2")
writer.add_name("ReDimNet2-B6 (Palabra.ai)")
writer.add_license("mit")
writer.add_url("https://github.com/PalabraAI/redimnet2")
writer.add_uint32("redimnet2.sample_rate", 16000)
writer.add_uint32("redimnet2.bands", 72)
writer.add_uint32("redimnet2.channels", 64)
writer.add_uint32("redimnet2.size", 192)
writer.add_array("redimnet2.blocks", blocks)
writer.add_array("redimnet2.widths", widths)
writer.add_array("redimnet2.hidden", hidden)
writer.add_array("redimnet2.band_steps", [1, 2, 1, 2, 1, 2])
writer.add_array("redimnet2.time_steps", [1, 1, 2, 2, 4, 4])
for name, value in tensors.items():
    if value.ndim == 2 and value.size >= 4096 and value.size % 32 == 0 and "taps" not in name and name != "filters":
        # 1 行の長さが 32 の倍数でないものもあるので、1 列に並べて 8 ビットにする
        kind = gguf.GGMLQuantizationType.Q8_0
        writer.add_tensor(name, gguf.quants.quantize(value.reshape(-1), kind), raw_dtype=kind)
    else:
        writer.add_tensor(name, value.reshape(-1))
writer.write_header_to_file()
writer.write_kv_data_to_file()
writer.write_tensors_to_file()
writer.close()
print(len(tensors), sum(value.size for value in tensors.values()), blocks, widths, hidden)
