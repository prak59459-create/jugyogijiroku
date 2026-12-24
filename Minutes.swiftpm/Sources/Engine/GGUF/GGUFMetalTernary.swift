import Foundation

/// 3 つの値だけの重み（PTQ1_0。並び方は GGUFTernary）と、入力の回転（GGUFRotation）の、GPU での計算。
///
/// 線形層の計算のしかたは、PrismML の llama.cpp（MIT License、Copyright (c) 2023-2026 The ggml authors）の
/// kernel_mul_mv_ptq1_0_f32_sn をもとにしている。
extension GGUFMetalSource {
    /// GPU に渡すシェーダー全体
    /// - Parameters:
    ///   - matrices: simdgroup の行列の計算も入れる（Apple7 以降の GPU だけ）
    ///   - ternary: 3 つの値だけの重みの計算も入れる
    static func library(matrices: Bool, ternary: Bool) -> String {
        var parts = [code]
        if ternary { parts.append(ternaryCode) }
        if matrices { parts.append(matrixCode) }
        if matrices && ternary { parts.append(ternaryMatrixCode) }
        // それぞれの終わりは改行ではないので、間に改行を入れる（先頭の #define が行の頭に来るように）
        return parts.joined(separator: "\n")
    }

    /// 1〜4 トークンの計算と、その threadgroup 1 つが受け持つ行
    static func ternary(tokens: Int) -> Kernel {
        switch tokens {
        case ...1: .linearTernaryRows
        case 2: .linearTernaryFew2
        case 3: .linearTernaryFew3
        default: .linearTernaryFew4
        }
    }
    static func ternaryRows(tokens: Int) -> Int { tokens > 2 ? 4 : 8 }
    /// これより多くのトークンは、行列の掛け算でまとめて計算する（行列の計算は 1 回が 32 トークン分なので、少ない時は 1〜4 トークンずつのほうが速い）
    static let ternaryFewTokens = 8
    /// 行列の掛け算で、threadgroup 1 つが受け持つ行・トークン
    static let ternaryMatrixRows = 32
    static let ternaryMatrixTokens = 32
    /// 回転の計算の、threadgroup のスレッドの数
    static let rotationThreads = 256

    /// 1〜4 トークンの計算で、1 つの行の組の列を分けて受け持つ SIMD グループの数（行の多い行列は、分けなくても GPU が埋まる）
    static func ternarySimds(rows: Int) -> Int { rows < 10_240 ? 2 : 1 }

    /// size 個ずつの回転の計算（無ければ nil）
    static func rotation(blockSize: Int) -> Kernel? {
        let kernels: [Int: Kernel] = [256: .rotateBlocks256, 512: .rotateBlocks512, 1024: .rotateBlocks1024, 2048: .rotateBlocks2048,
                                      4096: .rotateBlocks4096]
        return kernels[blockSize]
    }

    static let ternaryCode = """
    #define UNROLL _Pragma("clang loop unroll(full)")
    #define TERNARY_ROWS 8u
    #define TERNARY_BYTES 28u

    // 1 バイトに 3 進数で入った 5 個の値（0・1・2。1 を引くと −1・0・+1）を、2 ビットずつ並べた表
    constant ushort ternary_digits[256] = {
        0, 0, 256, 512, 64, 320, 576, 128, 384, 640, 16, 272, 528, 80, 336, 592,
        144, 400, 656, 32, 32, 288, 544, 96, 352, 608, 160, 416, 672, 4, 260, 516,
        68, 324, 580, 132, 388, 644, 20, 276, 276, 532, 84, 340, 596, 148, 404, 660,
        36, 292, 548, 100, 356, 612, 164, 420, 676, 8, 264, 520, 520, 72, 328, 584,
        136, 392, 648, 24, 280, 536, 88, 344, 600, 152, 408, 664, 40, 296, 552, 552,
        104, 360, 616, 168, 424, 680, 1, 257, 513, 65, 321, 577, 129, 385, 641, 17,
        273, 529, 81, 81, 337, 593, 145, 401, 657, 33, 289, 545, 97, 353, 609, 161,
        417, 673, 5, 261, 517, 69, 325, 325, 581, 133, 389, 645, 21, 277, 533, 85,
        341, 597, 149, 405, 661, 37, 293, 549, 101, 357, 357, 613, 165, 421, 677, 9,
        265, 521, 73, 329, 585, 137, 393, 649, 25, 281, 537, 89, 345, 601, 601, 153,
        409, 665, 41, 297, 553, 105, 361, 617, 169, 425, 681, 2, 258, 514, 66, 322,
        578, 130, 130, 386, 642, 18, 274, 530, 82, 338, 594, 146, 402, 658, 34, 290,
        546, 98, 354, 610, 162, 162, 418, 674, 6, 262, 518, 70, 326, 582, 134, 390,
        646, 22, 278, 534, 86, 342, 598, 150, 406, 406, 662, 38, 294, 550, 102, 358,
        614, 166, 422, 678, 10, 266, 522, 74, 330, 586, 138, 394, 650, 650, 26, 282,
        538, 90, 346, 602, 154, 410, 666, 42, 298, 554, 106, 362, 618, 170, 426, 682
    };

    // 1 トークン: threadgroup 1 つで TERNARY_ROWS 行。列は SIMD グループで分け、8 スレッドで 1 ブロック（128 個）を受け持つ。
    // slot 番目のスレッドは、0〜15 番のバイトのうち 2 つ、16〜23 番のうち 1 つ、後ろの 2 バイトのうち値 1 つ（合わせて 16 個）を計算する。
    // 表の 2 ビットの値 t を半精度の下の桁に置くと、ちょうど t × 2^(2n − 24) になる。入力に 2^(24 − 2n) を掛けておけば、
    // 値を整数から直さずに掛けられる（入力の倍率は 1 回掛ければ、どの行でも使える）。最後に入力の合計を引いて、値から 1 を引いたのと同じにする
    kernel void linear_ternary_rows(device const uchar *weights [[buffer(0)]],
                                    device const float *bias [[buffer(2)]],
                                    device const float *input [[buffer(3)]],
                                    device float *output [[buffer(4)]],
                                    device const float *aux [[buffer(6)]],
                                    constant Args &a [[buffer(7)]],
                                    uint2 group [[threadgroup_position_in_grid]],
                                    ushort tid [[thread_index_in_threadgroup]],
                                    ushort lane [[thread_index_in_simdgroup]],
                                    ushort simd [[simdgroup_index_in_threadgroup]],
                                    ushort simds [[simdgroups_per_threadgroup]]) {
        // 表は、threadgroup のメモリに写してから引くほうが速い
        threadgroup ushort digits[256];
        threadgroup float sums[2u * TERNARY_ROWS];
        for (ushort i = tid; i < 256; i += 32 * simds) { digits[i] = ternary_digits[i]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);

        const uint first = group.x * TERNARY_ROWS;
        const uint blocks = a.columns >> 7u;
        const uint rowBytes = blocks * TERNARY_BYTES;
        const uint last = a.rows - 1u - first;
        device const uchar *base = weights + a.weightSkip + ulong(first) * rowBytes;
        device const float *x = input + a.inOffset + group.y * a.inStride;

        const ushort slot = lane & 7;
        const ushort part = 8 * (slot & 1);
        const ushort tailShift = 2 * (slot >> 1);
        const ushort tailMask = ushort(3u << tailShift);
        const float tailScale = float(1u << (24u - tailShift));

        // c[2n]・c[2n + 1]: 0〜15 番のバイトの n 番目の値に掛ける入力、c[10 + n]: 16〜23 番のバイト、c[15]: 後ろの 2 バイト
        float c[16];
        float acc[TERNARY_ROWS] = { 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
        for (uint b = (lane >> 3) + 4u * simd; b < blocks; b += 4u * simds) {
            device const float *xb = x + b * 128u;
            float total = 0.0f;
            UNROLL for (ushort n = 0; n < 5; n++) {
                const float scale = float(1u << (24 - 2 * n));
                const float v0 = xb[n * 16 + 2 * slot];
                const float v1 = xb[n * 16 + 2 * slot + 1];
                const float v2 = xb[80 + n * 8 + slot];
                total += (v0 + v1) + v2;
                c[2 * n] = v0 * scale;
                c[2 * n + 1] = v1 * scale;
                c[10 + n] = v2 * scale;
            }
            const float tail = xb[120 + slot];
            total += tail;
            c[15] = tail * tailScale;

            const uint offset = b * TERNARY_BYTES;
            UNROLL for (ushort r = 0; r < TERNARY_ROWS; r++) {
                // 行が余った所は、最後の行を読んで、書かない
                device const uchar *p = base + (min(uint(r), last) * rowBytes + offset);
                const ushort pair = *((device const ushort *)(p + 2 * slot));
                const ushort single = *((device const ushort *)(p + 16 + 2 * (slot >> 1)));
                const uint tailBytes = *((device const uint *)(p + 24));
                const uint w01 = uint(digits[pair & 0xFF]) | (uint(digits[pair >> 8]) << 16);
                const ushort w2 = digits[(single >> part) & 0xFF];
                const ushort w3 = digits[(tailBytes >> part) & 0xFF] & tailMask;
                float sum = 0.0f;
                UNROLL for (ushort n = 0; n < 5; n++) {
                    const half2 h01 = as_type<half2>(w01 & (0x00030003u << (2 * n)));
                    const half h2 = as_type<half>(ushort(w2 & (3u << (2 * n))));
                    sum = fma(float(h01.x), c[2 * n], sum);
                    sum = fma(float(h01.y), c[2 * n + 1], sum);
                    sum = fma(float(h2), c[10 + n], sum);
                }
                sum = fma(float(as_type<half>(w3)), c[15], sum);
                acc[r] += float(as_type<half>(ushort(tailBytes >> 16))) * (sum - total);
            }
        }

        UNROLL for (ushort r = 0; r < TERNARY_ROWS; r++) {
            const float sum = simd_sum(acc[r]);
            if (lane == 0) { sums[simd * TERNARY_ROWS + r] = sum; }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (simd == 0 && lane < TERNARY_ROWS && first + lane < a.rows) {
            float sum = 0.0f;
            for (ushort i = 0; i < simds; i++) { sum += sums[i * TERNARY_ROWS + lane]; }
            linear_store(output, bias, aux, a, first + lane, group.y, sum);
        }
    }

    // 2〜4 トークンをまとめて（続きの予想を確かめる時）。計算は linear_ternary_rows と同じで、1 回読んだ重みを、どのトークンにも使う。
    // threadgroup 1 つで ROWS 行 × TOKENS トークン（group.y 番目の組）
    template <ushort TOKENS, ushort ROWS>
    kernel void linear_ternary_few(device const uchar *weights [[buffer(0)]],
                                   device const float *bias [[buffer(2)]],
                                   device const float *input [[buffer(3)]],
                                   device float *output [[buffer(4)]],
                                   device const float *aux [[buffer(6)]],
                                   constant Args &a [[buffer(7)]],
                                   uint2 group [[threadgroup_position_in_grid]],
                                   ushort tid [[thread_index_in_threadgroup]],
                                   ushort lane [[thread_index_in_simdgroup]],
                                   ushort simd [[simdgroup_index_in_threadgroup]],
                                   ushort simds [[simdgroups_per_threadgroup]]) {
        threadgroup ushort digits[256];
        threadgroup float sums[2u * ROWS * TOKENS];
        for (ushort i = tid; i < 256; i += 32 * simds) { digits[i] = ternary_digits[i]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);

        const uint first = group.x * ROWS;
        const uint start = group.y * TOKENS;
        const uint blocks = a.columns >> 7u;
        const uint rowBytes = blocks * TERNARY_BYTES;
        const uint last = a.rows - 1u - first;
        device const uchar *base = weights + a.weightSkip + ulong(first) * rowBytes;
        const ushort slot = lane & 7;
        const ushort part = 8 * (slot & 1);
        const ushort tailShift = 2 * (slot >> 1);
        const ushort tailMask = ushort(3u << tailShift);
        const float tailScale = float(1u << (24u - tailShift));

        // トークンが余った所は、最後のトークンを読んで、書かない
        device const float *x[TOKENS];
        UNROLL for (ushort t = 0; t < TOKENS; t++) { x[t] = input + a.inOffset + min(start + t, a.count - 1u) * a.inStride; }
        float c[TOKENS][16];
        float total[TOKENS];
        float acc[TOKENS][ROWS];
        UNROLL for (ushort t = 0; t < TOKENS; t++) {
            UNROLL for (ushort r = 0; r < ROWS; r++) { acc[t][r] = 0.0f; }
        }
        for (uint b = (lane >> 3) + 4u * simd; b < blocks; b += 4u * simds) {
            UNROLL for (ushort t = 0; t < TOKENS; t++) {
                device const float *xb = x[t] + b * 128u;
                float sum = 0.0f;
                UNROLL for (ushort n = 0; n < 5; n++) {
                    const float scale = float(1u << (24 - 2 * n));
                    const float v0 = xb[n * 16 + 2 * slot];
                    const float v1 = xb[n * 16 + 2 * slot + 1];
                    const float v2 = xb[80 + n * 8 + slot];
                    sum += (v0 + v1) + v2;
                    c[t][2 * n] = v0 * scale;
                    c[t][2 * n + 1] = v1 * scale;
                    c[t][10 + n] = v2 * scale;
                }
                const float tail = xb[120 + slot];
                total[t] = sum + tail;
                c[t][15] = tail * tailScale;
            }

            const uint offset = b * TERNARY_BYTES;
            UNROLL for (ushort r = 0; r < ROWS; r++) {
                device const uchar *p = base + (min(uint(r), last) * rowBytes + offset);
                const ushort pair = *((device const ushort *)(p + 2 * slot));
                const ushort single = *((device const ushort *)(p + 16 + 2 * (slot >> 1)));
                const uint tailBytes = *((device const uint *)(p + 24));
                const uint w01 = uint(digits[pair & 0xFF]) | (uint(digits[pair >> 8]) << 16);
                const ushort w2 = digits[(single >> part) & 0xFF];
                const ushort w3 = digits[(tailBytes >> part) & 0xFF] & tailMask;
                const float scale = float(as_type<half>(ushort(tailBytes >> 16)));
                float sum[TOKENS];
                UNROLL for (ushort t = 0; t < TOKENS; t++) { sum[t] = float(as_type<half>(w3)) * c[t][15] - total[t]; }
                UNROLL for (ushort n = 0; n < 5; n++) {
                    const half2 h01 = as_type<half2>(w01 & (0x00030003u << (2 * n)));
                    const half h2 = as_type<half>(ushort(w2 & (3u << (2 * n))));
                    UNROLL for (ushort t = 0; t < TOKENS; t++) {
                        sum[t] = fma(float(h01.x), c[t][2 * n], sum[t]);
                        sum[t] = fma(float(h01.y), c[t][2 * n + 1], sum[t]);
                        sum[t] = fma(float(h2), c[t][10 + n], sum[t]);
                    }
                }
                UNROLL for (ushort t = 0; t < TOKENS; t++) { acc[t][r] = fma(scale, sum[t], acc[t][r]); }
            }
        }

        UNROLL for (ushort t = 0; t < TOKENS; t++) {
            UNROLL for (ushort r = 0; r < ROWS; r++) {
                const float sum = simd_sum(acc[t][r]);
                if (lane == 0) { sums[(simd * TOKENS + t) * ROWS + r] = sum; }
            }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (simd == 0 && lane < ROWS * TOKENS) {
            const uint row = first + lane % ROWS;
            const uint token = start + lane / ROWS;
            if (row < a.rows && token < a.count) {
                float sum = 0.0f;
                for (ushort i = 0; i < simds; i++) { sum += sums[i * ROWS * TOKENS + lane]; }
                linear_store(output, bias, aux, a, row, token, sum);
            }
        }
    }

    typedef decltype(linear_ternary_few<2, 8>) linear_ternary_few_t;
    template [[host_name("linear_ternary_few2")]] kernel linear_ternary_few_t linear_ternary_few<2, 8>;
    template [[host_name("linear_ternary_few3")]] kernel linear_ternary_few_t linear_ternary_few<3, 4>;
    template [[host_name("linear_ternary_few4")]] kernel linear_ternary_few_t linear_ternary_few<4, 4>;

    // 4 個・16 個のアダマール変換（÷ √ はしない）。i 番目と j 番目の間の符号は、i と j の両方で立っているビットの数が奇数なら負
    inline float4 hadamard4(float4 v) {
        const float2 s = v.xz + v.yw;
        const float2 d = v.xz - v.yw;
        return float4(s.x + s.y, d.x + d.y, s.x - s.y, d.x - d.y);
    }

    inline void hadamard16(thread float4 *v) {
        const float4 s0 = v[0] + v[1];
        const float4 d0 = v[0] - v[1];
        const float4 s1 = v[2] + v[3];
        const float4 d1 = v[2] - v[3];
        v[0] = hadamard4(s0 + s1);
        v[1] = hadamard4(d0 + d1);
        v[2] = hadamard4(s0 - s1);
        v[3] = hadamard4(d0 - d1);
    }

    // 入力の N 個ずつに、符号とアダマール変換（÷ √N）を掛ける。threadgroup 1 つ（256 スレッド）で 1 ブロック（x = ブロック、y = トークン）。
    // ブロックの中の番号を p × 256 + q × 16 + r（p < N ÷ 256、q・r < 16）と見て、p・q・r の順に 16 個ずつ足し引きする。
    // Args: columns = 1 行の長さ、inOffset・inStride = 入力、outOffset・outStride = 出力。
    // size > 0 なら、先に size 個ずつのヘッドを並べ替える: j 番目には、入力の (j ÷ heads) + kvHeads × (j % heads) 番目を置く
    template <uint N>
    kernel void rotate_blocks(device const float *input [[buffer(0)]],
                              device const float *signs [[buffer(1)]],
                              device float *output [[buffer(2)]],
                              constant Args &a [[buffer(3)]],
                              uint2 group [[threadgroup_position_in_grid]],
                              uint tid [[thread_index_in_threadgroup]]) {
        constexpr uint P = N / 256u;
        threadgroup float4 storage[N / 4u];
        threadgroup float *shared = (threadgroup float *)storage;
        const uint start = group.x * N;
        device const float *x = input + a.inOffset + group.y * a.inStride;
        // N が 4096 より小さい時は、足りない所を 0 にして 16 個の変換をする（前の P 個は、P 個の変換と同じになる）
        float4 v[4] = { float4(0.0f), float4(0.0f), float4(0.0f), float4(0.0f) };
        UNROLL for (uint k = 0u; k < P; k++) {
            const uint e = start + k * 256u + tid;
            uint source = e;
            if (a.size > 0u) {
                const uint j = e / a.size;
                source = ((j / a.heads) + a.kvHeads * (j % a.heads)) * a.size + e % a.size;
            }
            v[k >> 2][k & 3u] = x[source] * signs[e];
        }
        hadamard16(v);
        UNROLL for (uint k = 0u; k < P; k++) { shared[k * 256u + tid] = v[k >> 2][k & 3u]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        // ここからは、(p, r) と (p, q) の組が P × 16 個
        const bool active = tid < P * 16u;
        if (active) {
            const uint first = (tid >> 4) * 256u + (tid & 15u);
            UNROLL for (uint k = 0u; k < 16u; k++) { v[k >> 2][k & 3u] = shared[first + k * 16u]; }
            hadamard16(v);
            UNROLL for (uint k = 0u; k < 16u; k++) { shared[first + k * 16u] = v[k >> 2][k & 3u]; }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (active) {
            UNROLL for (uint k = 0u; k < 4u; k++) { v[k] = storage[tid * 4u + k]; }
            hadamard16(v);
            const float scale = 1.0f / sqrt(float(N));
            device float *y = output + a.outOffset + group.y * a.outStride + start + tid * 16u;
            UNROLL for (uint k = 0u; k < 4u; k++) { *((device packed_float4 *)(y + k * 4u)) = packed_float4(v[k] * scale); }
        }
    }

    typedef decltype(rotate_blocks<256>) rotate_blocks_t;
    template [[host_name("rotate_blocks_256")]] kernel rotate_blocks_t rotate_blocks<256>;
    template [[host_name("rotate_blocks_512")]] kernel rotate_blocks_t rotate_blocks<512>;
    template [[host_name("rotate_blocks_1024")]] kernel rotate_blocks_t rotate_blocks<1024>;
    template [[host_name("rotate_blocks_2048")]] kernel rotate_blocks_t rotate_blocks<2048>;
    template [[host_name("rotate_blocks_4096")]] kernel rotate_blocks_t rotate_blocks<4096>;
    """

    /// たくさんのトークンをまとめて（プロンプトの読み込み）。threadgroup（SIMD グループ 4 つ）で TERNARY_TILE 行 × TERNARY_TILE トークン
    static let ternaryMatrixCode = """
    #define TERNARY_TILE 32u
    #define TERNARY_K 128u

    // 1 ブロック（128 個）のうち 32 個を半精度に戻して、row（その行の 128 個）に書く。quarter = 0〜3 で全部
    inline void ternary_unpack(threadgroup half *row, device const uchar *p, uint quarter) {
        const uint low = *((device const uint *)(p + 4u * quarter));
        const ushort middle = *((device const ushort *)(p + 16u + 2u * quarter));
        const uint tail = *((device const uint *)(p + 24u));
        const half scale = as_type<half>(ushort(tail >> 16u));
        const ushort4 w0 = ushort4(ternary_digits[low & 0xFFu], ternary_digits[(low >> 8u) & 0xFFu],
                                   ternary_digits[(low >> 16u) & 0xFFu], ternary_digits[low >> 24u]);
        const ushort2 w1 = ushort2(ternary_digits[middle & 0xFFu], ternary_digits[middle >> 8u]);
        const ushort2 w2 = ushort2(ternary_digits[tail & 0xFFu], ternary_digits[(tail >> 8u) & 0xFFu]);
        UNROLL for (ushort n = 0; n < 5; n++) {
            const half4 v0 = (half4((w0 >> ushort(2 * n)) & ushort(3)) - 1.0h) * scale;
            const half2 v1 = (half2((w1 >> ushort(2 * n)) & ushort(3)) - 1.0h) * scale;
            *((threadgroup half4 *)(row + n * 16 + 4u * quarter)) = v0;
            *((threadgroup half2 *)(row + 80 + n * 8 + 2u * quarter)) = v1;
        }
        *((threadgroup half2 *)(row + 120u + 2u * quarter)) = (half2((w2 >> ushort(2u * quarter)) & ushort(3)) - 1.0h) * scale;
    }

    kernel void linear_ternary_mma(device const uchar *weights [[buffer(0)]],
                                   device const float *bias [[buffer(2)]],
                                   device const float *input [[buffer(3)]],
                                   device float *output [[buffer(4)]],
                                   device const float *aux [[buffer(6)]],
                                   constant Args &a [[buffer(7)]],
                                   uint2 group [[threadgroup_position_in_grid]],
                                   uint tid [[thread_index_in_threadgroup]],
                                   uint simd [[simdgroup_index_in_threadgroup]],
                                   uint lane [[thread_index_in_simdgroup]]) {
        threadgroup half4 wStorage[TERNARY_TILE * TERNARY_K / 4u];
        threadgroup half4 xStorage[TERNARY_TILE * TERNARY_K / 4u];
        threadgroup float results[4u * 256u];
        threadgroup half *wTile = (threadgroup half *)wStorage;
        threadgroup half *xTile = (threadgroup half *)xStorage;
        const uint row0 = group.x * TERNARY_TILE;
        const uint t0 = group.y * TERNARY_TILE;
        const uint blocks = a.columns >> 7u;
        // スレッドは、1 行（1 トークン）の 1/4 ずつを読む
        const uint index = tid >> 2u;
        const uint quarter = tid & 3u;
        const bool hasRow = row0 + index < a.rows;
        const bool hasToken = t0 + index < a.count;
        device const uchar *w = weights + a.weightSkip + ulong(row0 + index) * (blocks * TERNARY_BYTES);
        device const float *x = input + a.inOffset + (t0 + index) * a.inStride + quarter * 32u;
        // 無い行・無いトークンの所は 0 にしておく（列を進めても変わらない）
        UNROLL for (uint i = 0u; i < 8u; i++) {
            if (!hasRow) { wStorage[index * 32u + quarter * 8u + i] = half4(0.0h); }
            if (!hasToken) { xStorage[index * 32u + quarter * 8u + i] = half4(0.0h); }
        }

        // SIMD グループ 1 つで 16 行 × 16 トークン（8 × 8 が 4 つ）
        const uint wFirst = (simd & 1u) * 16u * TERNARY_K;
        const uint xFirst = (simd >> 1u) * 16u * TERNARY_K;
        simdgroup_float8x8 a00 = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);
        simdgroup_float8x8 a01 = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);
        simdgroup_float8x8 a10 = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);
        simdgroup_float8x8 a11 = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);
        for (uint b = 0u; b < blocks; b++) {
            if (hasRow) { ternary_unpack(wTile + index * TERNARY_K, w + b * TERNARY_BYTES, quarter); }
            if (hasToken) {
                device const packed_float4 *source = (device const packed_float4 *)(x + b * TERNARY_K);
                UNROLL for (uint i = 0u; i < 8u; i++) { xStorage[index * 32u + quarter * 8u + i] = half4(float4(source[i])); }
            }
            threadgroup_barrier(mem_flags::mem_threadgroup);
            for (uint k = 0u; k < TERNARY_K; k += 8u) {
                simdgroup_half8x8 w0;
                simdgroup_half8x8 w1;
                simdgroup_half8x8 x0;
                simdgroup_half8x8 x1;
                simdgroup_load(w0, wTile + wFirst + k, TERNARY_K);
                simdgroup_load(w1, wTile + wFirst + 8u * TERNARY_K + k, TERNARY_K);
                simdgroup_load(x0, xTile + xFirst + k, TERNARY_K, ulong2(0, 0), true);
                simdgroup_load(x1, xTile + xFirst + 8u * TERNARY_K + k, TERNARY_K, ulong2(0, 0), true);
                simdgroup_multiply_accumulate(a00, w0, x0, a00);
                simdgroup_multiply_accumulate(a01, w0, x1, a01);
                simdgroup_multiply_accumulate(a10, w1, x0, a10);
                simdgroup_multiply_accumulate(a11, w1, x1, a11);
            }
            threadgroup_barrier(mem_flags::mem_threadgroup);
        }

        threadgroup float *mine = results + simd * 256u;
        simdgroup_store(a00, mine, 8u);
        simdgroup_store(a01, mine + 64u, 8u);
        simdgroup_store(a10, mine + 128u, 8u);
        simdgroup_store(a11, mine + 192u, 8u);
        simdgroup_barrier(mem_flags::mem_threadgroup);
        for (uint e = lane; e < 256u; e += 32u) {
            const uint row = row0 + (simd & 1u) * 16u + (e >> 7u) * 8u + ((e >> 3u) & 7u);
            const uint t = t0 + (simd >> 1u) * 16u + ((e >> 6u) & 1u) * 8u + (e & 7u);
            if (row < a.rows && t < a.count) { linear_store(output, bias, aux, a, row, t, mine[e]); }
        }
    }
    """
}
