import Foundation

/// 端末内の GGUF モデルで議事録を書く。計算は Engine で行い、GPU が使えない時は CPU を使う。
enum LocalWriter {
    enum Failure: LocalizedError {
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
    }

    struct Options: Sendable {
        var temperature = 0.1
        var topK = 50
        var repeatPenalty = 1.1
        /// 考える長さの上限。0 なら考えずに書く。
        /// 上限がないと、1.7B のモデルは下書きを繰り返して答えに進まないことがある。
        var thinkingTokens = 2000
        var answerTokens = 4000
        /// 途中まで書いた答えを見て、もう十分なら true を返す
        var isFinished: @Sendable (String) -> Bool = { _ in false }
    }

    private static let queue = DispatchQueue(label: "local-writer", qos: .userInitiated)
    /// 書いている途中の文章を、何トークンごとに知らせるか
    private static let interval = 4

    /// 考えた過程を除いた、答えの部分だけを返す。考えた過程は progress に渡す。
    /// model は LocalModel.writer を使える形にしたフォルダ。
    static func generate(
        model: URL, prompt: Prompt, options: Options, control: GenerationControl,
        progress: @escaping @Sendable (GenerationProgress) -> Void
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    try autoreleasepool { try write(model: model, prompt: prompt, options: options, control: control, progress: progress) }
                })
            }
        }
    }

    private static func write(
        model: URL, prompt: Prompt, options: Options, control: GenerationControl, progress: @escaping (GenerationProgress) -> Void
    ) throws -> String {
        progress(.loading)
        let tokenizer: HFTokenizer
        do { tokenizer = try HFTokenizer.load(directory: model) } catch { throw Failure.load(error.localizedDescription) }
        let ends = StopTokenResolver.resolve(
            tokenizer: tokenizer, eosToken: tokenizer.eosToken, generationConfigJSON: nil, configJSON: nil, extraTokens: [])

        let thinks = options.thinkingTokens > 0
        let text = """
            <|startoftext|><|im_start|>system
            \(clean(prompt.system))<|im_end|>
            <|im_start|>user
            \(clean(prompt.user))<|im_end|>
            <|im_start|>assistant
            \(thinks ? "<think>\n" + prompt.thinking : "<think></think>")
            """
        let tokens = tokenizer.encode(text, addSpecialTokens: false)
        let reader = try TokenReader(
            weights: LocalModel.writer.weights(in: model), limit: tokens.count + options.thinkingTokens + options.answerTokens + 64, control: control)
        var logits = try reader.read(tokens) { progress(.reading(Double($0) / Double(tokens.count))) }

        var parameters = GenerationParameters()
        parameters.temperature = options.temperature
        parameters.topK = options.topK
        parameters.topP = 1
        parameters.minP = 0
        parameters.repetitionPenalty = options.repeatPenalty
        var sampler = TokenSampler(parameters: parameters)
        var written: [Int] = []
        func next() -> Int {
            let token = sampler.sample(logits: &logits, previousTokens: written)
            written.append(token)
            return token
        }

        if thinks {
            let close = tokenizer.tokenID(for: "</think>")
            let thought = StreamingDetokenizer(tokenizer: tokenizer)
            var count = 0
            func report() { progress(.thinking(prompt.thinking + thought.text, Double(count) / Double(options.thinkingTokens))) }
            report()
            while true {
                let token = next()
                if count >= options.thinkingTokens || ends.contains(token) {
                    // 考えるのを打ち切って、答えを書かせる
                    logits = try reader.read(tokenizer.encode("\n</think>\n\n", addSpecialTokens: false))
                    break
                }
                logits = try reader.read([token])
                if token == close { break }
                _ = thought.append(token)
                count += 1
                if count % interval == 0 { report() }
            }
            _ = thought.flush()
            report()
        }

        let answer = StreamingDetokenizer(tokenizer: tokenizer)
        for count in 0..<options.answerTokens {
            let token = next()
            if ends.contains(token) {
                _ = answer.flush()
                return answer.text
            }
            _ = answer.append(token)
            if count % 20 == 0, options.isFinished(answer.text) { return answer.text }
            if count % interval == 0 { progress(.writing(answer.text)) }
            logits = try reader.read([token])
        }
        throw Failure.unfinished
    }

    /// 文字起こしに紛れた制御用の記号で、指示が書き換わらないようにする
    private static func clean(_ text: String) -> String {
        text.replacing(#/<\|[A-Za-z_]+\|>|<\/?think>/#, with: "")
    }
}

/// 単語を順に読ませ、次の単語の点数を返す。GPU が失敗したらやり直し、続けて失敗する時は CPU に切り替える。
private final class TokenReader {
    private static let retries = 3

    private let weights: URL
    private let limit: Int
    private let control: GenerationControl
    private var model: any GGUFEvaluator
    private var usesGPU: Bool
    /// これまでに読ませた単語すべて。CPU に切り替える時は最初から読み直す。
    private var tokens: [Int] = []

    init(weights: URL, limit: Int, control: GenerationControl) throws {
        self.weights = weights
        self.limit = limit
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
        var failures = 0
        while true {
            try check()
            let pauses = control.pauses
            // 長い計算を GPU に止められた時のために、やり直すたびに一度に読む数を減らす
            let batch = failures == 0 ? GGUFModel.maxBatch : max(1, 32 >> failures)
            do {
                return try autoreleasepool {
                    let start = model.length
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
