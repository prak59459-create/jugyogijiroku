import Foundation

/// エンコーダーの特徴を時刻の順に見て、それまでに書いた文字も踏まえながら、次の文字を 1 つずつ決める部分。
public final class HaasDecoder: @unchecked Sendable {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    public struct Label: Equatable {
        public var token: Int
        /// 聞こえた時刻（コマの番号）
        public var frame: Int
        /// ほかの文字と比べて、どのくらい確かか（0 から 1）
        public var trust: Float = 1

        public init(token: Int, frame: Int, trust: Float = 1) {
            self.token = token
            self.frame = frame
            self.trust = trust
        }
    }

    /// それまでの文字を覚えておく層
    private struct Layer {
        var normWeight: HaasBuffer
        var normBias: HaasBuffer
        /// 問い合わせ、見出し、中身、忘れやすさ、通す量、書き込む強さをまとめて作る行列
        var enter: HaasBuffer
        /// 直前の数文字を混ぜる重み（taps × channels）
        var taps: HaasBuffer
        /// 忘れる速さ
        var fade: HaasBuffer
        var fadeBias: HaasBuffer
        var fadeRate: HaasBuffer
        /// 読み出したものを通す量
        var gate: HaasBuffer
        var gateBias: HaasBuffer
        var resultScale: HaasBuffer
        var leave: HaasBuffer
    }

    /// 1 つの音声を読んでいる間の状態と作業場所
    private final class State {
        let histories: [HaasBuffer]
        let memories: [HaasBuffer]
        let mode: In
        let x: HaasBuffer
        let normed: HaasBuffer
        let entered: HaasBuffer
        let fades: HaasBuffer
        let table: HaasBuffer
        let change: HaasBuffer
        let read: HaasBuffer
        let gates: HaasBuffer
        let prediction: HaasBuffer
        let hidden: HaasBuffer
        let scores: HaasBuffer
        let temporary = HaasBuffer(HaasMath.temporaryCount)

        init(_ config: HaasModel.Config, mode: In) {
            let keys = config.memoryHeads * config.keySize, values = config.memoryHeads * config.valueSize
            histories = (0..<config.memoryLayers).map { _ in HaasBuffer((2 * keys + values) * config.taps) }
            memories = (0..<config.memoryLayers).map { _ in HaasBuffer(keys * config.valueSize) }
            self.mode = mode
            x = HaasBuffer(config.memoryWidth)
            normed = HaasBuffer(config.memoryWidth)
            entered = HaasBuffer(2 * keys + values + 2 * config.valueSize + config.memoryHeads)
            fades = HaasBuffer(keys)
            table = HaasBuffer(keys * config.valueSize)
            change = HaasBuffer(config.valueSize)
            read = HaasBuffer(values)
            gates = HaasBuffer(values)
            prediction = HaasBuffer(config.jointWidth)
            hidden = HaasBuffer(config.jointWidth)
            scores = HaasBuffer(config.vocabulary + 1 + config.durations.count)
        }
    }

    private let config: HaasModel.Config
    private let layers: [Layer]
    private let embedding: HaasBuffer
    /// 書き方の種類ごとに足す値（標準は 0）
    private let modes: HaasBuffer
    private let lastWeight: HaasBuffer
    private let lastBias: HaasBuffer
    private let prediction: HaasBuffer
    private let predictionBias: HaasBuffer
    private let output: HaasBuffer
    private let outputBias: HaasBuffer
    private let ones: HaasBuffer

    init(model: HaasModel) throws {
        let config = model.config, width = config.memoryWidth
        let heads = config.memoryHeads, value = config.valueSize
        let keys = heads * config.keySize, values = heads * value, channels = 2 * keys + values
        let root = "decoder.prediction.", labels = config.vocabulary + 1 + config.durations.count
        self.config = config
        layers = try (0..<config.memoryLayers).map { index in
            let name = root + "dec_rnn.layers.\(index).", norm = root + "dec_rnn.norms.\(index)."
            let enter = HaasBuffer((channels + 2 * value + heads) * width)
            var row = 0
            for (part, rows) in [("q_proj", keys), ("k_proj", keys), ("v_proj", values), ("f_proj.0", value), ("g_proj.0", value), ("b_proj", heads)] {
                try model.read(name + part + ".weight", count: rows * width, into: enter.pointer + row * width)
                row += rows
            }
            let taps = HaasBuffer(channels * config.taps)
            var channel = 0
            for (part, count) in [("q_conv1d", keys), ("k_conv1d", keys), ("v_conv1d", values)] {
                let turned = try model.transposed(name + part + ".weight", rows: count, columns: config.taps)
                HaasMath.copy(turned.pointer, stride: count, into: taps.pointer + channel, stride: channels, rows: config.taps, columns: count)
                channel += count
            }
            let rate = HaasBuffer(keys), logarithms = try model.values(name + "A_log", count: heads)
            for key in 0..<keys { rate.pointer[key] = -exp(logarithms.pointer[key / config.keySize]) }
            return Layer(
                normWeight: try model.values(norm + "weight", count: width), normBias: try model.values(norm + "bias", count: width),
                enter: enter, taps: taps,
                fade: try model.values(name + "f_proj.1.weight", count: keys * value), fadeBias: try model.values(name + "dt_bias", count: keys),
                fadeRate: rate,
                gate: try model.values(name + "g_proj.1.weight", count: values * value), gateBias: try model.values(name + "g_proj.1.bias", count: values),
                resultScale: try model.values(name + "o_norm.weight", count: value),
                leave: try model.values(name + "o_proj.weight", count: width * values))
        }
        embedding = try model.values(root + "embed.weight", count: (config.vocabulary + 1) * width)
        modes = HaasBuffer(config.modes.count * width)
        if config.modes.count > 1 {
            try model.read("mode_tags.prednet_term", count: (config.modes.count - 1) * width, into: modes.pointer + width)
        }
        lastWeight = try model.values(root + "dec_rnn.final_norm.weight", count: width)
        lastBias = try model.values(root + "dec_rnn.final_norm.bias", count: width)
        prediction = try model.values("joint.pred.weight", count: config.jointWidth * width)
        predictionBias = try model.values("joint.pred.bias", count: config.jointWidth)
        output = try model.values("joint.joint_net.2.weight", count: labels * config.jointWidth)
        outputBias = try model.values("joint.joint_net.2.bias", count: labels)
        ones = HaasBuffer(value)
        ones.pointer.update(repeating: 1, count: value)
    }

    /// mode は書き方の種類（config.modes の番号）。words があれば、登録した言葉を選びやすくする。
    public func decode(_ input: HaasEncoder.Output, mode: Int, words: HaasWordTree? = nil) -> [Label] {
        let state = State(config, mode: modes.pointer + mode * config.memoryWidth)
        advance(config.blank, state)
        var labels: [Label] = []
        var frame = 0, last = -1, repeats = 0, position = HaasWordTree.root
        while frame < input.frames {
            let heard = frame
            let (token, duration) = choose(input.values.pointer + frame * config.jointWidth, state, words, position)
            frame += duration
            guard token != config.blank else { continue }
            labels.append(Label(token: token, frame: heard, trust: trust(token, state)))
            repeats = last == heard ? repeats + 1 : 1
            last = heard
            advance(token, state)
            if let words { position = words.next(position, token) }
            // 同じ時刻に書き続けて止まることがないようにする
            if repeats >= config.maximumRepeats, frame == last { frame += 1 }
        }
        return labels
    }

    /// 次の文字と、進むコマ数
    private func choose(_ frame: In, _ state: State, _ words: HaasWordTree?, _ position: Int) -> (token: Int, duration: Int) {
        let hidden = state.hidden.pointer, scores = state.scores.pointer
        let labels = config.vocabulary + 1, width = config.jointWidth, count = labels + config.durations.count
        MiniVector.add(frame, state.prediction.pointer, hidden, width)
        HaasMath.rectify(hidden, width)
        HaasMath.multiply(output.pointer, hidden, scores, rows: count, inner: width, columns: 1)
        MiniMath.add(outputBias.pointer, into: scores, count: count)
        let duration = config.durations[HaasMath.indexOfMaximum(scores + labels, config.durations.count)]
        guard HaasMath.indexOfMaximum(scores, labels) != config.blank else { return (config.blank, max(duration, 1)) }
        if let words { MiniMath.add(words.bonus(position).pointer, into: scores, count: config.vocabulary) }
        return (HaasMath.indexOfMaximum(scores, config.vocabulary), duration)
    }

    /// choose で選んだ文字の確率。点数を書きつぶすので、選んだ後に 1 回だけ呼ぶ。
    private func trust(_ token: Int, _ state: State) -> Float {
        let scores = state.scores.pointer, labels = config.vocabulary + 1
        MiniVector.shift(scores, -scores[token], scores, labels)
        MiniVector.exp(scores, scores, labels)
        let sum = MiniVector.sum(scores, labels)
        return sum.isFinite ? 1 / max(sum, 1) : 0
    }

    /// 書いた文字を覚え、次の文字の予測を作る
    private func advance(_ token: Int, _ state: State) {
        let width = config.memoryWidth, x = state.x.pointer, normed = state.normed.pointer
        MiniVector.add(embedding.pointer + token * width, state.mode, x, width)
        for (index, layer) in layers.enumerated() {
            normalize(x, layer.normWeight, layer.normBias, into: normed)
            remember(layer, history: state.histories[index].pointer, memory: state.memories[index].pointer, state)
            MiniMath.add(normed, into: x, count: width)
        }
        normalize(x, lastWeight, lastBias, into: normed)
        HaasMath.multiply(prediction.pointer, normed, state.prediction.pointer, rows: config.jointWidth, inner: width, columns: 1)
        MiniMath.add(predictionBias.pointer, into: state.prediction.pointer, count: config.jointWidth)
    }

    private func normalize(_ x: In, _ weight: HaasBuffer, _ bias: HaasBuffer, into out: Out) {
        let width = config.memoryWidth
        MiniVector.shift(x, -MiniVector.mean(x, width), out, width)
        scale(out, width, 1, 1 / Float(width), config.memoryEpsilon)
        MiniVector.multiplyAdd(out, weight.pointer, bias.pointer, out, width)
    }

    /// x = x · factor / √(二乗の和 · share + epsilon)
    private func scale(_ x: Out, _ count: Int, _ factor: Float, _ share: Float, _ epsilon: Float) {
        MiniVector.scale(x, factor / (MiniMath.sumOfSquares(x, count: count) * share + epsilon).squareRoot(), x, count)
    }

    /// 記憶（見出し × 中身の表）を薄め、新しい文字を書き込み、必要なものを読み出す。state.normed を読んで、結果もそこに書く。
    private func remember(_ layer: Layer, history: Out, memory: Out, _ state: State) {
        let heads = config.memoryHeads, keySize = config.keySize, valueSize = config.valueSize, width = config.memoryWidth
        let keys = heads * keySize, values = heads * valueSize, channels = 2 * keys + values
        let temporary = state.temporary.pointer, table = state.table.pointer, read = state.read.pointer
        let query = state.entered.pointer
        let key = query + keys, value = key + keys, fade = value + values, gate = fade + valueSize, strength = gate + valueSize
        HaasMath.multiply(
            layer.enter.pointer, state.normed.pointer, query, rows: channels + 2 * valueSize + heads, inner: width, columns: 1)

        // 直前の数文字を混ぜる
        memmove(history, history + channels, channels * (config.taps - 1) * MemoryLayout<Float>.size)
        (history + channels * (config.taps - 1)).update(from: query, count: channels)
        MiniVector.fillZero(query, channels)
        for tap in 0..<config.taps {
            MiniVector.multiplyAdd(history + tap * channels, layer.taps.pointer + tap * channels, query, query, channels)
        }
        HaasMath.gate(query, by: query, channels, temporary: temporary)

        // 古い記憶を薄める
        let fades = state.fades.pointer
        HaasMath.multiply(layer.fade.pointer, fade, fades, rows: keys, inner: valueSize, columns: 1)
        MiniMath.add(layer.fadeBias.pointer, into: fades, count: keys)
        HaasMath.softplus(fades, fades, keys, temporary: temporary)
        MiniVector.multiply(fades, layer.fadeRate.pointer, fades, keys)
        MiniVector.exp(fades, fades, keys)
        HaasMath.multiply(fades, ones.pointer, table, rows: keys, inner: 1, columns: valueSize)
        MiniVector.multiply(memory, table, memory, keys * valueSize)

        for head in 0..<heads {
            let ask = query + head * keySize, label = key + head * keySize
            let shelf = memory + head * keySize * valueSize, change = state.change.pointer, result = read + head * valueSize
            scale(ask, keySize, 1 / Float(keySize).squareRoot(), 1, config.keyEpsilon)
            scale(label, keySize, 1, 1, config.keyEpsilon)
            // すでに覚えているものとの違いだけを書き込む
            HaasMath.multiply(label, shelf, change, rows: 1, inner: keySize, columns: valueSize)
            HaasMath.subtract(value + head * valueSize, change, change, valueSize)
            MiniVector.scale(change, 1 / (1 + exp(-strength[head])), change, valueSize)
            HaasMath.multiply(label, change, table, rows: keySize, inner: 1, columns: valueSize)
            MiniMath.add(table, into: shelf, count: keySize * valueSize)
            // 読み出す
            HaasMath.multiply(ask, shelf, result, rows: 1, inner: keySize, columns: valueSize)
            scale(result, valueSize, 1, 1 / Float(valueSize), config.memoryEpsilon)
            MiniVector.multiply(result, layer.resultScale.pointer, result, valueSize)
        }
        HaasMath.multiply(layer.gate.pointer, gate, state.gates.pointer, rows: values, inner: valueSize, columns: 1)
        MiniMath.add(layer.gateBias.pointer, into: state.gates.pointer, count: values)
        HaasMath.gate(read, by: state.gates.pointer, values, temporary: temporary)
        HaasMath.multiply(layer.leave.pointer, read, state.normed.pointer, rows: width, inner: values, columns: 1)
    }
}
