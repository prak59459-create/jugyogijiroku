import Foundation

/// 端末内の GGUF モデルで議事録を書く。計算は Engine で行い、GPU が使えない時は CPU を使う。
enum LocalWriter {
    enum Failure: Guided {
        case load(String)
        case memory
        case compute(String)
        case unfinished

        var errorDescription: String? {
            switch self {
            case .load(let reason): "モデルを読み込めません。\(reason)"
            case .memory: "メモリが足りません。ほかのアプリを閉じてから、もう一度作ってください。"
            case .compute(let reason): "モデルの計算に失敗しました。\(reason)"
            case .unfinished: "AI の出力が長すぎて終わりませんでした。もう一度作ってください。"
            }
        }

        var step: NextStep? {
            switch self {
            case .load: .models
            case .memory, .compute, .unfinished: .again
            }
        }

        var isMemory: Bool {
            if case .memory = self { true } else { false }
        }
    }

    struct Options: Sendable {
        var temperature = 0.1
        var topK = 50
        var topP = 1.0
        var repeatPenalty = 1.1
        /// 考える長さの上限。0 なら考えずに書く。
        /// 上限がないと、1.7B のモデルは下書きを繰り返して答えに進まないことがある。
        var thinkingTokens = 2000
        var answerTokens = 4000
        /// 長さの上限まで書いた時に、失敗にせず、そこまでを返す
        var cutsLong = false
        /// 続きを予想して、まとめて確かめる。書く文章は変わらず、速さだけが変わる。
        var guesses = true
        /// 途中まで書いた答えを見て、もう十分なら true を返す
        var isFinished: @Sendable (String) -> Bool = { _ in false }

        init(for chat: LocalModel.Chat) {
            guard chat == .bonsai else { return }
            // 考えさせると、同じことを繰り返して答えに進まないことがあり、考えなくても LFM3 より正確に書ける
            thinkingTokens = 0
            temperature = 0.3
            topK = 20
            topP = 0.8
            repeatPenalty = 1
        }
    }

    /// 途中まで書いた所を、ファイルに書いておく時の形
    private struct Written: Codable {
        /// モデルと、頼んだ文章の目印。違えば、続きからは書けない。
        var key: String
        /// 頼んだ文章の後に、これまでに書いたトークン
        var tokens: [Int] = []
        /// そのうち、考えた所の数。答えを書き始めるまでは nil。
        var thinking: Int?
    }

    private static let queue = DispatchQueue(label: "local-writer", qos: .userInitiated)
    /// 書いている途中の文章を、何トークンごとに知らせるか
    private static let interval = 4
    /// 何トークンごとに、ファイルに書いておくか
    private static let savingInterval = 64

    /// 考えた過程を除いた、答えの部分だけを返す。考えた過程は progress に渡す。
    /// folder は model を使える形にして置いたフォルダ。
    /// saved には途中まで書いた所を書いていき、同じ頼みの前の分があれば、その続きから書く。
    static func generate(
        model: LocalModel, in folder: URL, prompt: Prompt, options: Options, saved: URL? = nil, control: GenerationControl,
        progress: @escaping @Sendable (GenerationProgress) -> Void
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    try autoreleasepool {
                        try write(model: model, in: folder, prompt: prompt, options: options, saved: saved, control: control, progress: progress)
                    }
                })
            }
        }
    }

    private static func write(
        model: LocalModel, in folder: URL, prompt: Prompt, options: Options, saved: URL?, control: GenerationControl,
        progress: @escaping (GenerationProgress) -> Void
    ) throws -> String {
        progress(.loading)
        let chat = model.chat ?? .lfm3
        let tokenizer: HFTokenizer
        do { tokenizer = try HFTokenizer.load(directory: folder) } catch { throw Failure.load(error.localizedDescription) }
        let ends = StopTokenResolver.resolve(
            tokenizer: tokenizer, eosToken: tokenizer.eosToken, generationConfigJSON: nil, configJSON: nil, extraTokens: [])

        let thinks = options.thinkingTokens > 0
        let text = conversation(prompt, with: chat, thinks: thinks)
        let question = tokenizer.encode(text, addSpecialTokens: false)
        let key = Fingerprint.of(model.sha256 + text)
        var written = saved.flatMap { try? JSONFile.read(Written.self, at: $0) }.flatMap { $0.key == key ? $0 : nil } ?? Written(key: key)
        func save() {
            // 書けなくても、議事録は書き続ける
            if let saved { try? JSONFile.write(written, to: saved) }
        }
        let reader = try TokenReader(
            weights: model.weights(in: folder), limit: question.count + options.thinkingTokens + options.answerTokens + 64,
            guesses: options.guesses, control: control)
        let tokens = question + written.tokens
        var logits = try reader.read(tokens) { progress(.reading(Double($0) / Double(tokens.count))) }

        var parameters = GenerationParameters()
        parameters.temperature = options.temperature
        parameters.topK = options.topK
        parameters.topP = options.topP
        parameters.minP = 0
        parameters.repetitionPenalty = options.repeatPenalty
        var sampler = TokenSampler(parameters: parameters)
        func next() -> Int {
            while true {
                var scores = logits
                let token = sampler.sample(logits: &scores, previousTokens: written.tokens)
                // Bonsai の元のモデルは中国語が得意で、「开」のような中国の漢字が混ざることがある
                if chat == .bonsai, logits[token] > -Float.infinity, isForeign(tokenizer.decode([token], skipSpecialTokens: true)) {
                    logits[token] = -Float.infinity
                    continue
                }
                return token
            }
        }
        /// 選んだトークンを読ませて、次の点数を求める
        func add(_ new: [Int]) throws {
            written.tokens += new
            logits = try reader.read(new)
            if written.tokens.count % savingInterval == 0 { save() }
        }

        if thinks {
            let close = tokenizer.tokenID(for: "</think>")
            let thought = StreamingDetokenizer(tokenizer: tokenizer)
            for token in written.tokens.prefix(written.thinking ?? written.tokens.count) where token != close { _ = thought.append(token) }
            func report() {
                progress(.thinking(prompt.thinking + thought.text, min(Double(written.tokens.count) / Double(options.thinkingTokens), 1)))
            }
            report()
            while written.thinking == nil {
                let token = next()
                if written.tokens.count >= options.thinkingTokens || ends.contains(token) {
                    // 考えるのを打ち切って、答えを書かせる
                    try add(tokenizer.encode("\n</think>\n\n", addSpecialTokens: false))
                    written.thinking = written.tokens.count
                } else {
                    try add([token])
                    if token == close { written.thinking = written.tokens.count } else { _ = thought.append(token) }
                    if written.tokens.count % interval == 0 { report() }
                }
            }
            _ = thought.flush()
            report()
        }

        let answer = StreamingDetokenizer(tokenizer: tokenizer)
        let start = written.thinking ?? 0
        for token in written.tokens.dropFirst(start) { _ = answer.append(token) }
        while written.tokens.count - start < options.answerTokens {
            let token = next(), count = written.tokens.count - start
            if ends.contains(token) {
                _ = answer.flush()
                return answer.text
            }
            _ = answer.append(token)
            if count % 20 == 0, options.isFinished(answer.text) { return answer.text }
            if count % interval == 0 { progress(.writing(answer.text)) }
            try add([token])
        }
        if options.cutsLong { return answer.text }
        // 続きから書いても終わらないので、次は最初から書く
        if let saved { try? FileManager.default.removeItem(at: saved) }
        throw Failure.unfinished
    }

    /// モデルごとの形で、答えを書き始める所までの会話にする
    private static func conversation(_ prompt: Prompt, with chat: LocalModel.Chat, thinks: Bool) -> String {
        let messages = """
            <|im_start|>system
            \(clean(prompt.system))<|im_end|>
            <|im_start|>user
            \(clean(prompt.user))<|im_end|>
            <|im_start|>assistant

            """
        let start = thinks ? "<think>\n" + prompt.thinking : ""
        switch chat {
        case .lfm3: return "<|startoftext|>" + messages + (thinks ? start : "<think></think>")
        case .bonsai: return messages + (thinks ? start : "<think>\n\n</think>\n\n")
        }
    }

    /// 日本語では使わない漢字があるか。日本の文字コードに入っているかで見分ける。
    private static func isForeign(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            0x3400...0x9FFF ~= scalar.value && String(Character(scalar)).data(using: .shiftJIS) == nil
        }
    }

    /// 文字起こしに紛れた制御用の記号で、指示が書き換わらないようにする
    private static func clean(_ text: String) -> String {
        text.replacing(#/<\|[A-Za-z_]+\|>|<\/?think>/#, with: "")
    }
}

/// 単語を順に読ませ、次の単語の点数を返す。GPU が失敗したらやり直し、続けて失敗する時は CPU に切り替える。
/// 1 つずつ読む時は、続きの単語を予想して一緒に計算しておき、当たっていたら、次の計算を省く。
private final class TokenReader {
    private static let retries = 3
    /// 予想と一緒に、1 度に計算する単語の数の上限。これより多いと、GPU の計算のしかたが変わって遅くなる。
    private static let together = 8

    private let weights: URL
    private let limit: Int
    private let isGuessing: Bool
    private let control: GenerationControl
    private var model: any GGUFEvaluator
    private var usesGPU: Bool
    /// これまでに読ませた単語すべて。CPU に切り替える時は最初から読み直す。
    private var tokens: [Int] = []
    private var guesser = GGUFGuesser()
    private var cost = GGUFPassCost()
    /// 一緒に計算しておいた、続きの予想と、そのうち当たった数
    private var guesses: [Int] = []
    private var hits = 0

    init(weights: URL, limit: Int, guesses: Bool, control: GenerationControl) throws {
        self.weights = weights
        self.limit = limit
        isGuessing = guesses
        self.control = control
        (model, usesGPU) = try TokenReader.load(weights, limit: limit, control: control)
    }

    private static func load(_ weights: URL, limit: Int, control: GenerationControl) throws -> (any GGUFEvaluator, Bool) {
        while true {
            try control.checkpoint()
            let pauses = control.pauses
            let made: GGUFModelFactory.Made
            do {
                made = try autoreleasepool {
                    try GGUFModelFactory.make(store: weights, context: limit, useGPU: true, availableBytes: DeviceMemory.budget?.available)
                }
            } catch {
                throw LocalWriter.Failure.load(error.localizedDescription)
            }
            // 裏にいる間は GPU を使えないので、読み込む間に裏へ回っていたらやり直す
            if !made.isMetal, control.pauses != pauses { continue }
            // 途中で大きくすると、その時だけ倍のメモリが要る。先に最後までの分を用意する。
            do { try made.model.reserve(limit) } catch { throw LocalWriter.Failure.memory }
            return (made.model, made.isMetal)
        }
    }

    /// progress には、これまでに読んだ単語の数を渡す
    func read(_ new: [Int], progress: @escaping (Int) -> Void = { _ in }) throws -> [Float] {
        tokens += new
        for token in new { guesser.append(token) }
        if hits < guesses.count, new == [guesses[hits]], let model = model as? any GGUFSpeculativeEvaluator {
            hits += 1
            return model.verifiedLogits(hits)
        }
        settle()
        var failures = 0
        while true {
            try check()
            let pauses = control.pauses
            // 長い計算を GPU に止められた時のために、やり直すたびに一度に読む数を減らす
            let batch = failures == 0 ? GGUFModel.maxBatch : max(1, 32 >> failures)
            do {
                return try autoreleasepool {
                    let start = model.length
                    if failures == 0, start == tokens.count - 1 { return try readNext() }
                    return try model.evaluate(Array(tokens[start...]), batch: batch) { done in
                        progress(start + done)
                        try self.check()
                    }
                }
            } catch let error as GGUFMetalError {
                guard case .failed = error, usesGPU else { throw LocalWriter.Failure.compute(error.localizedDescription) }
                // 裏へ回ったための失敗は、前に戻ってから続きを計算する
                if control.pauses != pauses { continue }
                failures += 1
                if failures <= TokenReader.retries {
                    Thread.sleep(forTimeInterval: 0.2 * Double(failures))
                } else {
                    try switchToCPU()
                }
            } catch let error as GGUFError {
                throw LocalWriter.Failure.compute(error.localizedDescription)
            }
        }
    }

    /// 最後の 1 つを、続きの予想と一緒に計算する
    private func readNext() throws -> [Float] {
        let last = Array(tokens.suffix(1))
        guard let model = model as? any GGUFSpeculativeEvaluator else { return try model.evaluate(last) }
        // 前の予想が途中で外れていたら、当たった所までを、もう 1 度一緒に読む
        let needed = model.replayCount + 1
        var next: [Int] = []
        if isGuessing, let extra = cost.extra {
            let room = min(TokenReader.together, model.batchCapacity) - needed
            next = guesser.guess(limit: min(room, limit - tokens.count), cost: extra)
        }
        let started = ProcessInfo.processInfo.systemUptime
        let logits: [Float]
        if next.isEmpty {
            logits = try model.evaluate(last)
        } else {
            try model.verify(last + next)
            guesses = next
            logits = model.verifiedLogits(0)
        }
        cost.add(tokens: needed + next.count, seconds: ProcessInfo.processInfo.systemUptime - started)
        return logits
    }

    /// 予想のうち、当たった所までを読んだことにする
    private func settle() {
        guard !guesses.isEmpty else { return }
        (model as? any GGUFSpeculativeEvaluator)?.accept(hits)
        guesser.learn(hits: hits)
        guesses = []
        hits = 0
    }

    private func check() throws {
        try control.checkpoint()
        // iPadOS に終了させられる前に、自分で止める
        if DeviceMemory.budget?.isCritical == true { throw LocalWriter.Failure.memory }
    }

    private func switchToCPU() throws {
        model.releaseCache()
        do {
            model = try GGUFModelFactory.make(store: weights, context: limit, useGPU: false).model
        } catch {
            throw LocalWriter.Failure.load(error.localizedDescription)
        }
        usesGPU = false
    }
}
