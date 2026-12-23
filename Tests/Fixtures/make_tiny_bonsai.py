#!/usr/bin/env python3
"""Ternary Bonsai 2 の形をした、とても小さなモデル（重みは乱数）と、llama.cpp で計算した正解を作る。

    PYTHONPATH=<PrismML の llama.cpp の gguf-py> python make_tiny_bonsai.py <logits を書き出すプログラム（logits.cpp をビルドしたもの）>

このフォルダに tiny-bonsai.gguf・tiny-bonsai.json（出力層が別）と、tiny-bonsai-tied.gguf・tiny-bonsai-tied.json（埋め込みの表と共通）を書く。
重みは 3 つの値だけ（PTQ1_0）で、回転したまま置く（prism.hadamard.*）。どちらも https://github.com/PrismML-Eng/llama.cpp の形式。
正解は、同じ重みを Float32 で置いたモデルで計算する（PTQ1_0 のままだと、llama.cpp は入力を 8 ビットに丸めて掛けるので、少しずれる）。
"""
import base64
import json
import os
import subprocess
import sys
import tempfile

import gguf
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
DIM, HEADS, KV_HEADS, HEAD_DIM, BLOCK = 256, 4, 2, 64, 256
# DeltaNet: キーのヘッド 4 つ、バリューのヘッド 8 つ、大きさ 32、畳み込みの長さ 4
KEY_HEADS, VALUE_HEADS, STATE, CONV = 4, 8, 32, 4
SPECIAL = ["<|endoftext|>", "<|im_start|>", "<|im_end|>", "<think>", "</think>"]
POSITIONS = [0, 1, 7, 8, 31, 32, 40, 99]


def byte_tokens():
    """GPT-2 のバイト → 文字の表"""
    keep = [*range(33, 127), *range(161, 173), *range(174, 256)]
    extra = [b for b in range(256) if b not in keep]
    return [chr(b) if b in keep else chr(256 + extra.index(b)) for b in range(256)]


def ternary(rng, rows, columns, scale=1.4):
    """3 つの値だけの行列を、PTQ1_0 のバイトと Float32 の両方で返す"""
    digits = rng.integers(0, 3, size=(rows, columns // 128, 128))
    half = (scale / np.sqrt(columns * 2 / 3) * rng.uniform(0.6, 1.4, size=(rows, columns // 128))).astype(np.float16)
    packed = np.zeros((rows, columns // 128, 28), dtype=np.uint8)
    # バイトの並び: 5 個ずつ入った 16 バイト・8 バイト、4 個ずつ入った 2 バイト（上の桁から）
    for byte, width, count, element in [(0, 16, 5, 0), (16, 8, 5, 80), (24, 2, 4, 120)]:
        part = digits[:, :, element:element + width * count].reshape(rows, columns // 128, count, width)
        value = sum(part[:, :, n] * 3 ** (4 - n) for n in range(count))
        packed[:, :, byte:byte + width] = (value * 256 + 242) // 243
    packed[:, :, 26:] = half[..., None].view(np.uint8)
    dense = ((digits - 1) * half[..., None].astype(np.float32)).astype(np.float32)
    return packed.reshape(rows, -1), dense.reshape(rows, columns)


def tensors(rng, vocab, ff, layers, tied):
    """(名前, 値, 3 つの値だけの重みなら PTQ1_0 のバイト) の並び。layers は、注意の層なら True"""
    result, folded = [], []

    def matrix(name, rows, columns, scale=1.4):
        packed, dense = ternary(rng, rows, columns, scale)
        result.append((name, dense, packed))
        folded.append(name)

    def norm(name, size):
        result.append((name, (1 + 0.2 * rng.standard_normal(size)).astype(np.float32), None))

    def small(name, value):
        result.append((name, value.astype(np.float32), None))

    matrix("token_embd.weight", vocab, DIM, 4)
    if not tied:
        matrix("output.weight", vocab, DIM, 4)
    norm("output_norm.weight", DIM)
    for index, attention in enumerate(layers):
        p = f"blk.{index}."
        norm(p + "attn_norm.weight", DIM)
        norm(p + "post_attention_norm.weight", DIM)
        if attention:
            matrix(p + "attn_q.weight", 2 * HEADS * HEAD_DIM, DIM)
            matrix(p + "attn_k.weight", KV_HEADS * HEAD_DIM, DIM)
            matrix(p + "attn_v.weight", KV_HEADS * HEAD_DIM, DIM)
            norm(p + "attn_q_norm.weight", HEAD_DIM)
            norm(p + "attn_k_norm.weight", HEAD_DIM)
            matrix(p + "attn_output.weight", DIM, HEADS * HEAD_DIM)
        else:
            channels = (2 * KEY_HEADS + VALUE_HEADS) * STATE
            matrix(p + "attn_qkv.weight", channels, DIM)
            matrix(p + "attn_gate.weight", VALUE_HEADS * STATE, DIM)
            small(p + "ssm_conv1d.weight", 0.5 * rng.standard_normal((channels, CONV)))
            small(p + "ssm_alpha.weight", rng.standard_normal((VALUE_HEADS, DIM)) / np.sqrt(DIM))
            small(p + "ssm_beta.weight", rng.standard_normal((VALUE_HEADS, DIM)) / np.sqrt(DIM))
            small(p + "ssm_a", np.log(rng.uniform(1, 16, size=VALUE_HEADS)))
            small(p + "ssm_dt.bias", rng.uniform(-5, -1, size=VALUE_HEADS))
            norm(p + "ssm_norm.weight", STATE)
            matrix(p + "ssm_out.weight", DIM, VALUE_HEADS * STATE)
        matrix(p + "ffn_gate.weight", ff, DIM)
        matrix(p + "ffn_up.weight", ff, DIM)
        matrix(p + "ffn_down.weight", DIM, ff)
    return result, folded


def write(path, tokens, weights, folded, signs, ff, layers, tied, packed):
    """GGUF を書く（packed: 行列を PTQ1_0 で置く。False なら Float32）"""
    first = len(tokens) - len(SPECIAL)
    w = gguf.GGUFWriter(path, "qwen35")
    w.add_name("tiny bonsai")
    w.add_context_length(4096)
    w.add_embedding_length(DIM)
    w.add_block_count(len(layers))
    w.add_feed_forward_length(ff)
    w.add_head_count(HEADS)
    w.add_head_count_kv(KV_HEADS)
    w.add_key_length(HEAD_DIM)
    w.add_value_length(HEAD_DIM)
    w.add_layer_norm_rms_eps(1e-6)
    w.add_rope_dimension_count(16)
    w.add_rope_dimension_sections([3, 3, 2, 0])
    w.add_rope_freq_base(10000000.0)
    w.add_ssm_conv_kernel(CONV)
    w.add_ssm_state_size(STATE)
    w.add_ssm_group_count(KEY_HEADS)
    w.add_ssm_time_step_rank(VALUE_HEADS)
    w.add_ssm_inner_size(VALUE_HEADS * STATE)
    w.add_full_attention_interval(len(layers))
    tables = ["token_embd.weight"]
    if tied:
        w.add_prism_hadamard_tied_output(True)
    w.add_prism_hadamard_version(2 if tied else 1)
    w.add_prism_hadamard_block_size(BLOCK)
    w.add_prism_hadamard_transform("normalized-sylvester-walsh-hadamard")
    w.add_prism_hadamard_axis("input-last-dimension")
    w.add_prism_hadamard_sign_mode("explicit")
    w.add_prism_hadamard_weight_names([name for name in folded if name not in tables])
    w.add_prism_hadamard_sign_widths(sorted(signs))
    w.add_prism_hadamard_sign_values([int(v) for width in sorted(signs) for v in signs[width]])
    w.add_prism_hadamard_inverse_weight_names(tables)
    w.add_prism_hadamard_gdn_v_grouped(True)
    w.add_tokenizer_model("gpt2")
    w.add_tokenizer_pre("qwen35")
    w.add_token_list(tokens)
    w.add_token_types([1] * first + [3] * len(SPECIAL))
    w.add_token_merges(["a b", "ab c", "Ġ a"])
    w.add_pad_token_id(first)
    w.add_bos_token_id(first)
    w.add_eos_token_id(first + 2)
    w.add_add_bos_token(False)
    for name, dense, data in weights:
        if packed and data is not None:
            w.add_tensor(name, data, raw_dtype=gguf.GGMLQuantizationType.PTQ1_0)
        else:
            w.add_tensor(name, dense)
    w.write_header_to_file()
    w.write_kv_data_to_file()
    w.write_tensors_to_file()
    w.close()


def make(name, seed, ff, layers, tied):
    rng = np.random.default_rng(seed)
    tokens = byte_tokens() + ["ab", "abc", "Ġa"] + SPECIAL
    weights, folded = tensors(rng, len(tokens), ff, layers, tied)
    signs = {width: rng.choice([-1, 1], size=width) for width in {DIM, ff}}
    path = os.path.join(HERE, name + ".gguf")
    write(path, tokens, weights, folded, signs, ff, layers, tied, packed=True)
    ids = [int(t) for t in rng.integers(0, len(tokens), size=POSITIONS[-1] + 1)]
    with tempfile.TemporaryDirectory() as folder:
        exact = os.path.join(folder, "exact.gguf")
        write(exact, tokens, weights, folded, signs, ff, layers, tied, packed=False)
        read = []
        for file in [exact, path]:
            result = subprocess.run([sys.argv[1], file] + [str(t) for t in ids], stdout=subprocess.PIPE, check=True)
            read.append(np.frombuffer(result.stdout, dtype=np.float32).reshape(len(ids), len(tokens)))
    logits, rounded = read
    with open(os.path.join(HERE, name + ".json"), "w") as f:
        json.dump({"tokens": ids, "vocab": len(tokens), "positions": POSITIONS,
                   "logits": base64.b64encode(logits[POSITIONS].tobytes()).decode()}, f)
    print(f"{name}: {os.path.getsize(path)} bytes, logits std {logits.std():.3f}, finite {np.isfinite(logits).all()}, "
          f"PTQ1_0 in llama.cpp differs by {np.abs(logits - rounded).max():.4f}")


def main():
    make("tiny-bonsai", 5, 512, [False, True], tied=False)
    make("tiny-bonsai-tied", 6, 256, [False, True], tied=True)


if __name__ == "__main__":
    main()
