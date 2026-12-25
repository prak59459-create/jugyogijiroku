import Foundation

/// 音の並びを前後から読み、時刻ごとの特徴に変える部分（Conformer）。
/// 1 つの音声は [チャンネル][時間] の行列で持つ。1 層ずつ重みを Float に戻し、渡された音声を全部その層まで進めてから、次の層へ移る。
public final class HaasEncoder: @unchecked Sendable {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    /// 1 つの音声の特徴（frames × jointWidth）
    public struct Output {
        public var values: HaasBuffer
        public var frames: Int
    }

    /// 1 層分の行列。Float に戻す時も、この順に並べる。
    private enum Part: Int {
        case enter1, leave1, query, key, value, gather, position, expand, reduce, enter2, leave2
    }

    /// 時刻ごとに平均 0、ばらつき 1 にそろえてから掛ける値
    private struct Norm {
        var weight: In
        var bias: In

        init(_ model: HaasModel, _ name: String) throws {
            weight = try model.vector(name + ".weight", count: model.config.width)
            bias = try model.vector(name + ".bias", count: model.config.width)
        }
    }

    private struct Layer {
        var matrices: [HaasModel.Matrix]
        var feed1: Norm
        var attention: Norm
        var convolution: Norm
        var feed2: Norm
        var last: Norm
        /// heads × headWidth
        var contentBias: In
        var positionBias: In
        /// width × kernel
        var taps: In
        var tapBias: In
    }

    /// 1 スレッド分の作業場所
    private final class Place {
        let wide: HaasBuffer
        let normed: HaasBuffer
        let query: HaasBuffer
        let key: HaasBuffer
        let value: HaasBuffer
        let gathered: HaasBuffer
        let line: HaasBuffer
        let queryRows: HaasBuffer
        let keyRows: HaasBuffer
        let positionRows: HaasBuffer
        let products: HaasBuffer
        let shifted: HaasBuffer
        let scores: HaasBuffer
        let valueRows: HaasBuffer
        let results: HaasBuffer
        let temporary = HaasBuffer(HaasMath.temporaryCount)

        init(_ config: HaasModel.Config, frames: Int) {
            let width = config.width, head = width / config.heads
            wide = HaasBuffer(width * max(config.expansion, 2) * frames)
            normed = HaasBuffer(width * frames)
            query = HaasBuffer(width * frames)
            key = HaasBuffer(width * frames)
            value = HaasBuffer(width * frames)
            gathered = HaasBuffer(width * frames)
            line = HaasBuffer(2 * frames + config.kernel)
            queryRows = HaasBuffer((head + 1) * frames)
            keyRows = HaasBuffer((head + 1) * frames)
            positionRows = HaasBuffer((head + 1) * 2 * frames)
            products = HaasBuffer(2 * frames * frames)
            shifted = HaasBuffer(frames * frames)
            scores = HaasBuffer(frames * frames)
            valueRows = HaasBuffer(head * frames)
            results = HaasBuffer(head * frames)
        }
    }

    private let config: HaasModel.Config
    /// layers はファイルの中の重みを直接指すので、ファイルを開いたままにしておく
    private let model: HaasModel
    private let layers: [Layer]
    private let output: HaasBuffer
    private let outputBias: HaasBuffer
    /// 声紋から、チャンネルごとに掛ける値と足す値を決める行列（2 × width 行）。決まった人の声だけを追う時に使う。
    private let voice: (weight: HaasBuffer, bias: HaasBuffer)?
    /// 1 層分の重みを Float に戻す場所と、その中の行列の位置
    private let weights: HaasBuffer
    private let offsets: [Int]
    private let ones: HaasBuffer
    private var head: Int { config.width / config.heads }

    init(model: HaasModel) throws {
        let config = model.config, width = config.width, wide = width * config.expansion
        self.config = config
        self.model = model
        layers = try (0..<config.layers).map { index in
            let name = "encoder.layers.\(index)."
            func matrix(_ part: String, _ rows: Int, _ columns: Int) throws -> HaasModel.Matrix {
                try model.matrix(name + part + ".weight", rows: rows, columns: columns)
            }
            return Layer(
                matrices: [
                    try matrix("feed_forward1.linear1", wide, width), try matrix("feed_forward1.linear2", width, wide),
                    try matrix("self_attn.linear_q", width, width), try matrix("self_attn.linear_k", width, width),
                    try matrix("self_attn.linear_v", width, width), try matrix("self_attn.linear_out", width, width),
                    try matrix("self_attn.linear_pos", width, width),
                    try matrix("conv.pointwise_conv1", 2 * width, width), try matrix("conv.pointwise_conv2", width, width),
                    try matrix("feed_forward2.linear1", wide, width), try matrix("feed_forward2.linear2", width, wide),
                ],
                feed1: try Norm(model, name + "norm_feed_forward1"), attention: try Norm(model, name + "norm_self_att"),
                convolution: try Norm(model, name + "norm_conv"), feed2: try Norm(model, name + "norm_feed_forward2"),
                last: try Norm(model, name + "norm_out"),
                contentBias: try model.vector(name + "self_attn.pos_bias_u", count: width),
                positionBias: try model.vector(name + "self_attn.pos_bias_v", count: width),
                taps: try model.vector(name + "conv.depthwise_conv.weight", count: width * config.kernel),
                tapBias: try model.vector(name + "conv.depthwise_conv.bias", count: width))
        }
        output = try model.values("joint.enc.weight", count: config.jointWidth * width)
        outputBias = try model.values("joint.enc.bias", count: config.jointWidth)
        if config.voiceSize > 0 {
            let name = "speaker_modulation.proj.0."
            let weight = try model.values(name + "weight", count: 2 * width * config.voiceSize)
            voice = (weight: weight, bias: try model.values(name + "bias", count: 2 * width))
        } else {
            voice = nil
        }
        var offsets: [Int] = [], count = 0
        for matrix in layers.first?.matrices ?? [] {
            offsets.append(count)
            count += matrix.count
        }
        self.offsets = offsets
        weights = HaasBuffer(count)
        ones = HaasBuffer(width)
        ones.pointer.update(repeating: 1, count: width)
    }

    /// 長さの違う音声をまとめて読む。inputs は width × frames の行列で、中身は書き換える。
    /// 1 層進むたびに checkpoint を呼ぶ。
    func callAsFunction(_ inputs: [(values: HaasBuffer, frames: Int)], checkpoint: (Double) throws -> Void) rethrows -> [Output] {
        guard let longest = inputs.map(\.frames).max() else { return [] }
        let places = (0..<min(HaasMath.threads, inputs.count)).map { _ in Place(config, frames: longest) }
        // 長いものから始めると、最後に 1 つだけ残って待つことが減る
        let order = inputs.indices.sorted { inputs[$0].frames > inputs[$1].frames }
        let table = positions(longest)
        let distances = HaasBuffer(config.heads * (head + 1) * (2 * longest - 1))
        for (index, layer) in layers.enumerated() {
            try checkpoint(Double(index) / Double(layers.count))
            unpack(layer)
            position(layer, table: table.pointer, longest: longest, into: distances.pointer)
            HaasMath.parallel(inputs.count, places: places) { turn, place in
                let input = inputs[order[turn]]
                advance(input.values.pointer, frames: input.frames, layer: layer, positions: distances.pointer, longest: longest, place: place)
            }
        }
        return inputs.map { input in
            let turned = HaasBuffer(config.jointWidth * input.frames), values = HaasBuffer(config.jointWidth * input.frames)
            HaasMath.multiply(
                output.pointer, input.values.pointer, turned.pointer, rows: config.jointWidth, inner: config.width, columns: input.frames)
            HaasMath.transpose(turned.pointer, rows: config.jointWidth, columns: input.frames, into: values.pointer)
            MiniMath.addBias(outputBias.pointer, to: values.pointer, rows: input.frames, columns: config.jointWidth)
            return Output(values: values, frames: input.frames)
        }
    }

    /// この声紋（長さは 1）の人の声だけを聞き取るように、読む前の特徴（width × frames）を変える
    func follow(_ print: [Float], in inputs: [(values: HaasBuffer, frames: Int)]) {
        guard let voice, print.count == config.voiceSize else { return }
        let width = config.width, change = HaasBuffer(2 * width)
        print.withUnsafeBufferPointer { print in
            HaasMath.multiply(voice.weight.pointer, print.baseAddress!, change.pointer, rows: 2 * width, inner: print.count, columns: 1)
        }
        MiniMath.add(voice.bias.pointer, into: change.pointer, count: 2 * width)
        for input in inputs {
            for channel in 0..<width {
                let line = input.values.pointer + channel * input.frames
                MiniVector.scaleShift(line, 1 + change.pointer[channel], change.pointer[width + channel], line, input.frames)
            }
        }
        withExtendedLifetime(change) {}
    }

    // MARK: 層の準備

    private func weight(_ part: Part) -> In { In(weights.pointer + offsets[part.rawValue]) }

    private func unpack(_ layer: Layer) {
        let rows = 128
        var jobs: [(part: Int, rows: Range<Int>)] = []
        for (part, matrix) in layer.matrices.enumerated() {
            for start in stride(from: 0, to: matrix.rows, by: rows) { jobs.append((part, start..<min(start + rows, matrix.rows))) }
        }
        HaasMath.parallel(jobs.count) { index in
            let job = jobs[index], matrix = layer.matrices[job.part]
            matrix.unpack(rows: job.rows, into: weights.pointer + offsets[job.part] + job.rows.lowerBound * matrix.columns)
        }
    }

    /// 離れ方を表す波（width × (2 × frames − 1)）。左端が frames − 1 コマ前、右端が frames − 1 コマ後。
    private func positions(_ frames: Int) -> HaasBuffer {
        let count = 2 * frames - 1
        let table = HaasBuffer(config.width * count), distances = HaasBuffer(count), angles = HaasBuffer(count)
        for index in 0..<count { distances.pointer[index] = Float(frames - 1 - index) }
        let step = Float(-log(config.positionBase) / Double(config.width))
        for channel in stride(from: 0, to: config.width, by: 2) {
            MiniVector.scale(distances.pointer, exp(Float(channel) * step), angles.pointer, count)
            HaasMath.sine(angles.pointer, table.pointer + channel * count, count)
            HaasMath.cosine(angles.pointer, table.pointer + (channel + 1) * count, count)
        }
        return table
    }

    /// 波に、この層の重みを掛けておく（heads × (head + 1) × count）。最後の 1 行は、位置だけで決まる分。
    private func position(_ layer: Layer, table: In, longest: Int, into out: Out) {
        let count = 2 * longest - 1, head = self.head
        HaasMath.parallel(config.heads) { index in
            let rows = out + index * (head + 1) * count
            HaasMath.multiply(weight(.position) + index * head * config.width, table, rows, rows: head, inner: config.width, columns: count)
            HaasMath.multiply(layer.positionBias + index * head, rows, rows + head * count, rows: 1, inner: head, columns: count)
        }
    }

    // MARK: 1 つの音声を 1 層進める

    private func advance(_ x: Out, frames: Int, layer: Layer, positions: In, longest: Int, place: Place) {
        feed(x, frames, layer.feed1, .enter1, .leave1, place)
        attend(x, frames, layer, positions: positions, longest: longest, place)
        convolve(x, frames, layer, place)
        feed(x, frames, layer.feed2, .enter2, .leave2, place)
        normalize(x, frames, layer.last, into: x, place)
    }

    private func normalize(_ x: In, _ frames: Int, _ norm: Norm, into out: Out, _ place: Place) {
        let width = config.width, line = place.line.pointer
        HaasMath.multiply(ones.pointer, x, line, rows: 1, inner: width, columns: frames)
        MiniVector.scale(line, 1 / Float(width), line, frames)
        for channel in 0..<width { HaasMath.subtract(x + channel * frames, line, out + channel * frames, frames) }
        let squares = place.wide.pointer
        HaasMath.square(out, squares, width * frames)
        HaasMath.multiply(ones.pointer, squares, line, rows: 1, inner: width, columns: frames)
        MiniVector.scaleShift(line, 1 / Float(width), config.layerEpsilon, line, frames)
        HaasMath.inverseSquareRoot(line, frames)
        for channel in 0..<width {
            let row = out + channel * frames
            MiniVector.multiply(row, line, row, frames)
            MiniVector.scaleShift(row, norm.weight[channel], norm.bias[channel], row, frames)
        }
    }

    /// 時刻ごとに、幅を広げて戻す
    private func feed(_ x: Out, _ frames: Int, _ norm: Norm, _ enter: Part, _ leave: Part, _ place: Place) {
        let width = config.width, wide = width * config.expansion
        normalize(x, frames, norm, into: place.normed.pointer, place)
        let hidden = place.wide.pointer, result = place.gathered.pointer
        HaasMath.multiply(weight(enter), place.normed.pointer, hidden, rows: wide, inner: width, columns: frames)
        HaasMath.gate(hidden, by: hidden, wide * frames, temporary: place.temporary.pointer)
        HaasMath.multiply(weight(leave), hidden, result, rows: width, inner: wide, columns: frames)
        MiniVector.scaleAdd(result, 0.5, x, x, width * frames)
    }

    /// ほかの時刻から、関係のある所を集める
    private func attend(_ x: Out, _ frames: Int, _ layer: Layer, positions: In, longest: Int, _ place: Place) {
        let width = config.width, head = self.head
        let input = place.normed.pointer
        normalize(x, frames, layer.attention, into: input, place)
        let entries: [(part: Part, target: HaasBuffer)] = [(.query, place.query), (.key, place.key), (.value, place.value)]
        for entry in entries {
            HaasMath.multiply(weight(entry.part), input, entry.target.pointer, rows: width, inner: width, columns: frames)
        }
        let columns = 2 * frames - 1, scale = 1 / Float(head).squareRoot()
        let keys = place.keyRows.pointer, near = place.positionRows.pointer, scores = place.scores.pointer
        for index in 0..<config.heads {
            let first = index * head
            // 問い合わせに 1 を足した行を加え、相手や位置だけで決まる分も同じ掛け算で足す
            let turned = place.results.pointer, queries = place.queryRows.pointer
            HaasMath.transpose(place.query.pointer + first * frames, rows: head, columns: frames, into: turned)
            queries.update(repeating: 1, count: frames * (head + 1))
            HaasMath.copy(turned, stride: head, into: queries, stride: head + 1, rows: frames, columns: head)
            keys.update(from: place.key.pointer + first * frames, count: head * frames)
            HaasMath.multiply(layer.contentBias + first, keys, keys + head * frames, rows: 1, inner: head, columns: frames)
            HaasMath.copy(
                positions + index * (head + 1) * (2 * longest - 1) + longest - frames, stride: 2 * longest - 1,
                into: near, stride: columns, rows: head + 1, columns: columns)

            HaasMath.multiply(queries, keys, scores, rows: frames, inner: head + 1, columns: frames)
            HaasMath.multiply(queries, near, place.products.pointer, rows: frames, inner: head + 1, columns: columns)
            // i 行 j 列に、i と j の離れ方に当たる列を持ってくる
            HaasMath.copy(
                place.products.pointer + frames - 1, stride: max(2 * frames - 2, 1), into: place.shifted.pointer, stride: frames,
                rows: frames, columns: frames)
            MiniMath.add(place.shifted.pointer, into: scores, count: frames * frames)
            MiniVector.scale(scores, scale, scores, frames * frames)
            HaasMath.softmax(scores, rows: frames, columns: frames)

            HaasMath.transpose(place.value.pointer + first * frames, rows: head, columns: frames, into: place.valueRows.pointer)
            HaasMath.multiply(scores, place.valueRows.pointer, turned, rows: frames, inner: frames, columns: head)
            HaasMath.transpose(turned, rows: frames, columns: head, into: place.gathered.pointer + first * frames)
        }
        HaasMath.multiply(weight(.gather), place.gathered.pointer, input, rows: width, inner: width, columns: frames)
        MiniMath.add(input, into: x, count: width * frames)
    }

    /// 前後の数コマを混ぜる
    private func convolve(_ x: Out, _ frames: Int, _ layer: Layer, _ place: Place) {
        let width = config.width, half = config.kernel / 2, line = place.line.pointer
        let input = place.normed.pointer, wide = place.wide.pointer
        normalize(x, frames, layer.convolution, into: input, place)
        HaasMath.multiply(weight(.expand), input, wide, rows: 2 * width, inner: width, columns: frames)
        HaasMath.gate(wide, by: wide + width * frames, width * frames, temporary: place.temporary.pointer)
        MiniVector.fillZero(line, frames + 2 * half)
        for channel in 0..<width {
            let row = wide + channel * frames
            (line + half).update(from: row, count: frames)
            HaasMath.correlate(line, layer.taps + channel * config.kernel, taps: config.kernel, row, frames)
            MiniVector.shift(row, layer.tapBias[channel], row, frames)
        }
        HaasMath.gate(wide, by: wide, width * frames, temporary: place.temporary.pointer)
        HaasMath.multiply(weight(.reduce), wide, input, rows: width, inner: width, columns: frames)
        MiniMath.add(input, into: x, count: width * frames)
    }
}
