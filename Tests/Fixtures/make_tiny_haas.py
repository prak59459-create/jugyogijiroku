#!/usr/bin/env python3
"""文字起こしのモデル Haas の形をした、とても小さなモデル（重みは乱数）と、公式のプログラムで計算した正解を作る。

    python make_tiny_haas.py <haas-gguf（https://github.com/third-intelligence/Haas-ASR の ondevice/gguf をビルドしたもの）>

このフォルダに tiny-haas.gguf と tiny-haas.json を書く。gguf パッケージ（llama.cpp の gguf-py）を使う。
取り違えに気づけるよう、大きさはなるべく全部違う数にしてある。
"""
import base64
import json
import os
import subprocess
import sys
import tempfile
import wave

import gguf
import gguf.quants
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
F32, F16, Q8 = gguf.GGMLQuantizationType.F32, gguf.GGMLQuantizationType.F16, gguf.GGMLQuantizationType.Q8_0
BINS, CHANNELS, DIM, HEADS, EXPANSION, KERNEL, LAYERS = 32, 8, 32, 4, 3, 5, 2
PRED, PRED_LAYERS, PRED_HEADS, KEY, VALUE, TAPS = 24, 2, 3, 8, 4, 3
JOINT, SPEAKER = 20, 12
WORDS = ["▁", "。", "、", "?", *"あいうえおかきくけこ語光abc", "▁あ", "あい", "いう", "ab", "▁ab", "abc", "かき", "かきく"]
PIECES = ["<unk>", "<pad>"] + [f"<0x{b:02X}>" for b in range(256)] + WORDS
TYPES = [2, 3] + [6] * 256 + [1] * len(WORDS)
SCORES = [0.0] * 258 + [-float(i) for i in range(len(WORDS))]
VOCAB = len(PIECES)
DURATIONS = [0, 1, 2, 3, 4]


def filterbank():
    """高い音ほど幅の広い三角の窓"""
    edges = 256 * np.linspace(0, 1, BINS + 2) ** 1.5
    k = np.arange(257)
    rise = (k - edges[:-2, None]) / np.diff(edges)[:-1, None]
    fall = (edges[2:, None] - k) / np.diff(edges)[1:, None]
    return np.maximum(0, np.minimum(rise, fall)).astype(np.float32)[None] * 0.02


def weights():
    rng = np.random.default_rng(5)

    def matrix(rows, columns, scale=1.0):
        return (rng.standard_normal((rows, columns)) * scale / np.sqrt(columns)).astype(np.float32)

    def vector(size, middle=0.0, scale=0.2):
        return (middle + scale * rng.standard_normal(size)).astype(np.float32)

    out = [("preprocessor.featurizer.window", np.hanning(400).astype(np.float32), F32), ("preprocessor.featurizer.fb", filterbank(), F32)]
    p = "encoder.pre_encode."
    for conv, inputs in [(0, None), (2, 3), (5, 6)]:
        out += [(f"{p}conv.{conv}.weight", vector((CHANNELS, 1, 3, 3), 0.1, 0.4), F32), (f"{p}conv.{conv}.bias", vector(CHANNELS), F32)]
        if inputs:
            out += [(f"{p}conv.{inputs}.weight", matrix(CHANNELS, CHANNELS, 1.5).reshape(CHANNELS, CHANNELS, 1, 1), F32),
                    (f"{p}conv.{inputs}.bias", vector(CHANNELS), F32)]
    out += [(p + "out.weight", matrix(DIM, CHANNELS * BINS // 8), Q8), (p + "out.bias", vector(DIM), F32)]
    for index in range(LAYERS):
        p = f"encoder.layers.{index}."
        for name in ["norm_feed_forward1", "norm_self_att", "norm_conv", "norm_feed_forward2", "norm_out"]:
            out += [(p + name + ".weight", vector(DIM, 1), F32), (p + name + ".bias", vector(DIM), F32)]
        for name in ["feed_forward1", "feed_forward2"]:
            # 32 の倍数でない行は 8 ビットにできないので、広げた側は半精度にする
            out += [(f"{p}{name}.linear1.weight", matrix(DIM * EXPANSION, DIM, 1.5), Q8), (f"{p}{name}.linear2.weight", matrix(DIM, DIM * EXPANSION, 1.5), Q8)]
        for name in "qkv":
            out.append((f"{p}self_attn.linear_{name}.weight", matrix(DIM, DIM, 1.5), Q8))
        out += [(p + "self_attn.linear_out.weight", matrix(DIM, DIM), Q8), (p + "self_attn.linear_pos.weight", matrix(DIM, DIM, 2), F16)]
        out += [(p + "self_attn.pos_bias_u", vector((HEADS, DIM // HEADS), 0, 0.5), F32), (p + "self_attn.pos_bias_v", vector((HEADS, DIM // HEADS), 0, 0.5), F32)]
        out += [(p + "conv.pointwise_conv1.weight", matrix(2 * DIM, DIM, 1.5), Q8), (p + "conv.pointwise_conv2.weight", matrix(DIM, DIM, 1.5), Q8)]
        out += [(p + "conv.depthwise_conv.weight", vector((DIM, 1, KERNEL), 0, 0.5), F32), (p + "conv.depthwise_conv.bias", vector(DIM), F32)]

    p, keys, values = "decoder.prediction.", PRED_HEADS * KEY, PRED_HEADS * VALUE
    out.append((p + "embed.weight", matrix(VOCAB + 1, PRED, 4), F16))
    for index in range(PRED_LAYERS):
        l, n = f"{p}dec_rnn.layers.{index}.", f"{p}dec_rnn.norms.{index}."
        out += [(n + "weight", vector(PRED, 1), F32), (n + "bias", vector(PRED), F32)]
        for name, rows in [("q", keys), ("k", keys), ("v", values)]:
            out += [(f"{l}{name}_proj.weight", matrix(rows, PRED, 2), F16), (f"{l}{name}_conv1d.weight", vector((rows, 1, TAPS), 0.3, 0.5), F16)]
        out += [(l + "f_proj.0.weight", matrix(VALUE, PRED), F16), (l + "f_proj.1.weight", matrix(keys, VALUE), F16), (l + "dt_bias", vector(keys, -1, 0.5), F32)]
        out += [(l + "g_proj.0.weight", matrix(VALUE, PRED), F16), (l + "g_proj.1.weight", matrix(values, VALUE), F16), (l + "g_proj.1.bias", vector(values), F32)]
        out += [(l + "A_log", vector(PRED_HEADS, 0.3, 0.4), F32), (l + "b_proj.weight", matrix(PRED_HEADS, PRED), F16)]
        out += [(l + "o_norm.weight", vector(VALUE, 1), F32), (l + "o_proj.weight", matrix(PRED, values, 2), F16)]
    out += [(p + "dec_rnn.final_norm.weight", vector(PRED, 1), F32), (p + "dec_rnn.final_norm.bias", vector(PRED), F32)]
    out += [("joint.enc.weight", matrix(JOINT, DIM, 2), F16), ("joint.enc.bias", vector(JOINT), F32)]
    out += [("joint.pred.weight", matrix(JOINT, PRED, 2), F16), ("joint.pred.bias", vector(JOINT), F32)]
    # 文字を出さない所と、進むコマ数がほどよく混ざるようにする
    bias = np.zeros(VOCAB + 1 + len(DURATIONS), np.float32)
    bias[VOCAB] = 5.5
    out += [("joint.joint_net.2.weight", matrix(len(bias), JOINT, 7), F16), ("joint.joint_net.2.bias", bias, F32)]
    out.append(("mode_tags.prednet_term", vector((1, PRED), 0, 1.5), F32))
    # 決まった人の声だけを追うための行列
    out += [("speaker_modulation.proj.0.weight", matrix(2 * DIM, SPEAKER, 2), F16), ("speaker_modulation.proj.0.bias", vector(2 * DIM), F32)]
    return out


def write(path, tensors, plain):
    """plain なら、同じ値を全部 Float で書く（公式のプログラムは、8 ビットの重みの時は途中の値も丸めるため）"""
    w = gguf.GGUFWriter(path, "haas")
    w.add_name("tiny haas")
    w.add_uint32("haas.sample_rate", 16000)
    w.add_uint32("haas.vocab_size", VOCAB)
    w.add_uint32("haas.blank_id", VOCAB)
    p = "haas.preprocessor."
    for key, value in [("n_fft", 512), ("win_length", 400), ("hop_length", 160), ("n_mels", BINS)]:
        w.add_uint32(p + key, value)
    for key, value in [("preemph", 0.97), ("mag_power", 2.0), ("log_zero_guard_value", 2.0 ** -24), ("normalize_eps", 1e-5)]:
        w.add_float32(p + key, value)
    for key, value in [("log_zero_guard_type", "add"), ("normalize", "per_feature")]:
        w.add_string(p + key, value)
    for key in ["center", "log"]:
        w.add_bool(p + key, True)
    p = "haas.encoder."
    for key, value in [("n_layers", LAYERS), ("d_model", DIM), ("n_heads", HEADS), ("ff_expansion_factor", EXPANSION),
                       ("conv_kernel_size", KERNEL), ("subsampling_factor", 8), ("feat_in", BINS)]:
        w.add_int32(p + key, value)
    for key, value in [("layer_norm_eps", 1e-5), ("pos_emb_base", 10000.0)]:
        w.add_float32(p + key, value)
    for key, value in [("subsampling", "dw_striding"), ("self_attention_model", "rel_pos"), ("conv_norm_type", "batch_norm")]:
        w.add_string(p + key, value)
    for key, value in [("xscaling", True), ("untie_biases", True), ("batch_norm_folded", True), ("use_bias", False)]:
        w.add_bool(p + key, value)
    p = "haas.prednet."
    for key, value in [("pred_hidden", PRED), ("pred_rnn_layers", PRED_LAYERS), ("kda_num_heads", PRED_HEADS), ("kda_head_dim", KEY), ("kda_conv_size", TAPS)]:
        w.add_int32(p + key, value)
    for key, value in [("kda_expand_v", VALUE / KEY), ("norm_eps", 1e-5), ("qk_l2norm_eps", 1e-6)]:
        w.add_float32(p + key, value)
    for key in ["kda_final_norm", "blank_as_pad"]:
        w.add_bool(p + key, True)
    w.add_int32("haas.joint.joint_hidden", JOINT)
    w.add_string("haas.joint.activation", "relu")
    w.add_key_value("haas.decoding.durations", DURATIONS, gguf.GGUFValueType.ARRAY, gguf.GGUFValueType.INT32)
    w.add_int32("haas.decoding.max_symbols", 4)
    w.add_string("haas.speaker.kind", "film")
    w.add_key_value("haas.speaker.layers", [0], gguf.GGUFValueType.ARRAY, gguf.GGUFValueType.INT32)
    w.add_int32("haas.speaker.embedding_dim", SPEAKER)
    w.add_string("haas.modes.default", "verbatim")
    w.add_array("haas.modes.tags", ["intended"])
    w.add_tokenizer_model("llama")
    w.add_token_list(PIECES)
    w.add_token_scores(SCORES)
    w.add_token_types(TYPES)
    w.add_unk_token_id(0)
    w.add_string("haas.tokenizer.no_space_before", "、。?")
    w.add_string("haas.tokenizer.model_type", "bpe")
    for name, value, kind in tensors:
        stored = gguf.quants.quantize(value, kind) if kind != F32 else value
        if plain:
            w.add_tensor(name, gguf.quants.dequantize(stored, kind) if kind != F32 else value)
        else:
            w.add_tensor(name, stored, raw_dtype=kind)
    w.write_header_to_file()
    w.write_kv_data_to_file()
    w.write_tensors_to_file()
    w.close()


def sound():
    """高さと大きさの変わる音に、雑音を重ねる"""
    rng = np.random.default_rng(3)
    t = np.arange(int(2.7 * 16000)) / 16000
    tone = sum(np.sin(2 * np.pi * (f * t + 90 * np.sin(2 * np.pi * r * t) / r)) / n for n, (f, r) in enumerate([(180, 0.7), (640, 1.3), (1900, 2.1)], 1))
    loud = np.clip(np.sin(2 * np.pi * 1.1 * t) * 0.6 + 0.5, 0.02, 1)
    return np.round((0.25 * tone * loud + 0.02 * rng.standard_normal(len(t))) * 32767).clip(-32768, 32767).astype("<i2")


def main():
    tensors, audio = weights(), sound()
    path = os.path.join(HERE, "tiny-haas.gguf")
    write(path, tensors, plain=False)
    result = {"audio": base64.b64encode(audio.tobytes()).decode(), "tokens": {}}
    with tempfile.TemporaryDirectory() as folder:
        plain, clip = os.path.join(folder, "plain.gguf"), os.path.join(folder, "clip.wav")
        write(plain, tensors, plain=True)
        with wave.open(clip, "wb") as f:
            f.setnchannels(1), f.setsampwidth(2), f.setframerate(16000)
            f.writeframes(audio.tobytes())
        for mode in ["verbatim", "intended"]:
            out = os.path.join(folder, mode)
            os.mkdir(out)
            subprocess.run([sys.argv[1], "-m", plain, "-f", clip, "--mode", mode, "--dump", out], check=True, capture_output=True)
            dump = {name.split(".")[-2]: np.load(os.path.join(out, name)) for name in os.listdir(out)}
            result["tokens"][mode] = dump["tokens"].tolist()
            if mode == "verbatim":
                for name in ["mel", "subsampled", "projected"]:
                    result[name] = base64.b64encode(dump[name].astype("<f4").tobytes()).decode()
                print({name: (value.shape, float(np.abs(value).mean())) for name, value in dump.items()})
        # 声紋（長さは 1）を渡した時
        voice = np.random.default_rng(8).standard_normal(SPEAKER)
        voice = (voice / np.linalg.norm(voice)).astype("<f4")
        name, out = os.path.join(folder, "voice.f32"), os.path.join(folder, "voice")
        voice.tofile(name)
        os.mkdir(out)
        subprocess.run([sys.argv[1], "-m", plain, "-f", clip, "--speaker", name, "--dump", out], check=True, capture_output=True)
        dump = {name.split(".")[-2]: np.load(os.path.join(out, name)) for name in os.listdir(out)}
        result["tokens"]["voice"] = dump["tokens"].tolist()
        result["voice"], result["followed"] = (base64.b64encode(value.astype("<f4").tobytes()).decode() for value in (voice, dump["projected"]))
    with open(os.path.join(HERE, "tiny-haas.json"), "w") as f:
        json.dump(result, f)
    print(result["tokens"], [PIECES[t] for t in result["tokens"]["verbatim"]])
    print(os.path.getsize(path), os.path.getsize(os.path.join(HERE, "tiny-haas.json")))


if __name__ == "__main__":
    main()
