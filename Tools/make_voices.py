"""声を見分けるモデル CAM++ を、アプリに入れる GGUF に作り直す。

使い方: python3 make_voices.py <ONNX のファイル> <教室の声の平均 (npy)> <出力する GGUF>

もとは Alibaba の 3D-Speaker の CAM++（iic/speech_campplus_sv_zh_en_16k-common_advanced、Apache License 2.0）。
ONNX は https://huggingface.co/csukuangfj/speaker-embedding-models の 3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx を使う。
教室の声の平均は、Common Voice（CC0）の 142 人の声を、いろいろな教室の響きと雑音で遠い声にして、このモデルに聞かせたものの平均。
要るもの: numpy、onnx、gguf
"""

import re
import sys

import gguf
import numpy as np
import onnx
from onnx import numpy_helper

source, center, target = sys.argv[1:4]
graph = onnx.load(source).graph
values = {item.name: numpy_helper.to_array(item) for item in graph.initializer}
for node in graph.node:
    if node.op_type == "Constant" and node.attribute[0].HasField("t"):
        values[node.output[0]] = numpy_helper.to_array(node.attribute[0].t)


def name(output):
    """「/xvector/block1/tdnnd1/cam_layer/linear1/Conv_output_0」を「block1.1.mask1」にする"""
    path = output.replace("/Conv_output_0", "").replace("/BatchNormalization_output_0", "").replace("/xvector/", "").replace("/head/", "head.")
    path = path.strip("/").replace("/", ".")
    path = re.sub(r"layer(\d)\.layer\d\.(\d)", r"layer\1.\2", path).replace("shortcut.shortcut.0", "shortcut")
    path = path.replace("cam_layer.linear_local", "local").replace("cam_layer.linear", "mask").replace("tdnnd", "")
    path = re.sub(r"nonlinear1?\.batchnorm", "norm", path)
    return {"embedding": "dense.norm", "tdnn.linear": "tdnn"}.get(path, path.replace(".linear1", ".narrow").replace(".linear", ""))


tensors = {}
for node in graph.node:
    if node.op_type == "Conv":
        weight = values[node.input[1]].astype(np.float32)
        # 計算では、時刻、周波数、チャンネルの順に並べて掛ける
        order = (0, 3, 2, 1) if weight.ndim == 4 else (0, 2, 1)
        weight = weight.transpose(order).reshape(len(weight), -1)
        key = name(node.output[0])
        if key == "tdnn":
            # 前の段の結果は「周波数 × チャンネル」に並んでいるので、重みの方を合わせる
            weight = weight.reshape(len(weight), 5, 32, 10).transpose(0, 1, 3, 2).reshape(len(weight), -1)
        tensors[key + ".weight"] = weight
        if len(node.input) > 2:
            tensors[key + ".bias"] = values[node.input[2]].astype(np.float32)
    elif node.op_type == "BatchNormalization":
        scale, shift, mean, variance = (values[item].astype(np.float64) for item in node.input[1:5])
        epsilon = next(item.f for item in node.attribute if item.name == "epsilon")
        scale = scale / np.sqrt(variance + epsilon)
        tensors[name(node.output[0]) + ".scale"] = scale.astype(np.float32)
        tensors[name(node.output[0]) + ".shift"] = (shift - mean * scale).astype(np.float32)
tensors["center"] = np.load(center).astype(np.float32)

writer = gguf.GGUFWriter(target, "campplus")
writer.add_name("CAM++ (3D-Speaker, zh-en common advanced)")
writer.add_license("apache-2.0")
writer.add_url("https://modelscope.cn/models/iic/speech_campplus_sv_zh_en_16k-common_advanced")
writer.add_uint32("campplus.sample_rate", 16000)
writer.add_uint32("campplus.bins", 80)
writer.add_uint32("campplus.size", 192)
writer.add_array("campplus.layers", [12, 24, 16])
writer.add_array("campplus.dilations", [1, 2, 2])
for key, value in tensors.items():
    if value.ndim == 2 and value.shape[1] % 32 == 0:
        kind = gguf.GGMLQuantizationType.Q8_0
        writer.add_tensor(key, gguf.quants.quantize(value, kind), raw_dtype=kind)
    else:
        writer.add_tensor(key, value)
writer.write_header_to_file()
writer.write_kv_data_to_file()
writer.write_tensors_to_file()
writer.close()
print(len(tensors), sum(value.size for value in tensors.values()))
