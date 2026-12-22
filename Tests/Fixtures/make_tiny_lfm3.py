#!/usr/bin/env python3
"""LFM3 の形をした、とても小さなモデル（重みは乱数）と、llama.cpp で計算した正解を作る。

    python make_tiny_lfm3.py <logits を書き出すプログラム（logits.cpp をビルドしたもの）>

このフォルダに tiny-lfm3.gguf と tiny-lfm3.json を書く。gguf パッケージ（llama.cpp の gguf-py）を使う。
系列は 300 トークン。短い畳み込みの記録（直近 256 個）と、直近だけを見る層の窓（16 個）の両方を超える長さにしてある。
"""
import base64
import json
import os
import subprocess
import sys

import gguf
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
DIM, FF, HEADS, LENGTH, WINDOW = 32, 64, 4, 7, 16
HEAD_DIM = DIM // HEADS
# 0 の層は短い畳み込み。注意の層のうち 4 番目は、直近だけを見る
KV_HEADS = [0, 0, 1, 0, 1, 0]
SLIDING = [False, False, False, False, True, False]
SPECIAL = ["<|pad|>", "<|startoftext|>", "<|endoftext|>", "<|im_start|>", "<|im_end|>", "<think>", "</think>"]
POSITIONS = [0, 1, 6, 7, 15, 16, 40, 128, 255, 256, 262, 299]


def byte_tokens():
    """GPT-2 のバイト → 文字の表"""
    keep = [*range(33, 127), *range(161, 173), *range(174, 256)]
    extra = [b for b in range(256) if b not in keep]
    return [chr(b) if b in keep else chr(256 + extra.index(b)) for b in range(256)]


def main():
    rng = np.random.default_rng(11)
    path = os.path.join(HERE, "tiny-lfm3.gguf")
    tokens = byte_tokens() + ["ab", "abc", "Ġa"] + SPECIAL
    first = len(tokens) - len(SPECIAL)

    def matrix(rows, columns, scale=1.4):
        return (rng.standard_normal((rows, columns)) * scale / np.sqrt(columns)).astype(np.float32)

    def norm(size):
        return (1 + 0.2 * rng.standard_normal(size)).astype(np.float32)

    w = gguf.GGUFWriter(path, "lfm3")
    w.add_name("tiny lfm3")
    w.add_context_length(4096)
    w.add_embedding_length(DIM)
    w.add_block_count(len(KV_HEADS))
    w.add_feed_forward_length(FF)
    w.add_head_count(HEADS)
    w.add_array("lfm3.attention.head_count_kv", KV_HEADS)
    w.add_key_length(HEAD_DIM)
    w.add_value_length(HEAD_DIM)
    w.add_layer_norm_rms_eps(1e-5)
    w.add_rope_dimension_count(HEAD_DIM)
    w.add_rope_freq_base(1000000.0)
    w.add_float32("lfm3.rope.freq_base_swa", 10000.0)
    w.add_sliding_window(WINDOW)
    w.add_array("lfm3.attention.sliding_window_pattern", SLIDING)
    w.add_uint32("lfm3.shortconv.l_cache", LENGTH)
    w.add_file_type(0)
    w.add_tokenizer_model("gpt2")
    w.add_tokenizer_pre("lfm2")
    w.add_token_list(tokens)
    w.add_token_types([1] * first + [3] * len(SPECIAL))
    w.add_token_merges(["a b", "ab c", "Ġ a"])
    w.add_pad_token_id(first)
    w.add_bos_token_id(first + 1)
    w.add_eos_token_id(first + 4)
    w.add_add_bos_token(False)

    w.add_tensor("token_embd.weight", matrix(len(tokens), DIM, 4))
    w.add_tensor("output_norm.weight", norm(DIM))
    w.add_tensor("rope_freqs.weight", np.linspace(1, 8, HEAD_DIM // 2).astype(np.float32))
    for index, kv in enumerate(KV_HEADS):
        p = f"blk.{index}."
        for name in ["attn_norm", "post_attention_norm", "ffn_norm", "post_ffw_norm"]:
            w.add_tensor(p + name + ".weight", norm(DIM))
        if kv == 0:
            w.add_tensor(p + "shortconv.conv.weight", (0.5 * rng.standard_normal((DIM, LENGTH))).astype(np.float32))
            w.add_tensor(p + "shortconv.in_proj.weight", matrix(3 * DIM, DIM))
            w.add_tensor(p + "shortconv.out_proj.weight", matrix(DIM, DIM))
        else:
            w.add_tensor(p + "attn_q.weight", matrix(HEADS * HEAD_DIM, DIM))
            w.add_tensor(p + "attn_k.weight", matrix(kv * HEAD_DIM, DIM))
            w.add_tensor(p + "attn_v.weight", matrix(kv * HEAD_DIM, DIM))
            w.add_tensor(p + "attn_q_norm.weight", norm(HEAD_DIM))
            w.add_tensor(p + "attn_k_norm.weight", norm(HEAD_DIM))
            w.add_tensor(p + "attn_gate.weight", matrix(HEADS, DIM, 3))
            w.add_tensor(p + "attn_output.weight", matrix(DIM, HEADS * HEAD_DIM))
        w.add_tensor(p + "ffn_gate.weight", matrix(FF, DIM))
        w.add_tensor(p + "ffn_up.weight", matrix(FF, DIM))
        w.add_tensor(p + "ffn_down.weight", matrix(DIM, FF))
    w.write_header_to_file()
    w.write_kv_data_to_file()
    w.write_tensors_to_file()
    w.close()

    ids = [first + 1] + [int(t) for t in rng.integers(0, len(tokens), size=299)]
    result = subprocess.run([sys.argv[1], path] + [str(t) for t in ids], capture_output=True, check=True)
    logits = np.frombuffer(result.stdout, dtype=np.float32).reshape(len(ids), len(tokens))
    with open(os.path.join(HERE, "tiny-lfm3.json"), "w") as f:
        json.dump({"tokens": ids, "vocab": len(tokens), "positions": POSITIONS,
                   "logits": base64.b64encode(logits[POSITIONS].tobytes()).decode()}, f)
    print(f"{os.path.getsize(path)} bytes, logits std {logits.std():.3f}, finite {np.isfinite(logits).all()}")


if __name__ == "__main__":
    main()
