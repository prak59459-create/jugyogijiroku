import Foundation

/// GGUF モデルを llama.cpp で動かす。
/// llama.cpp を組み込んでいないビルド（Swift Playground など）では使えない。
enum LlamaRunner {
    enum Failure: LocalizedError {
        case unavailable
        case load
        case memory
        case process(Int32)
        case unfinished

        var errorDescription: String? {
            switch self {
            case .unavailable: "このビルドには GGUF を動かす部品 (llama.cpp) が入っていません。Xcode の Minutes.xcodeproj から入れてください。"
            case .load: "モデルを読み込めません。"
            case .memory: "メモリが足りません。ほかのアプリを閉じてから、もう一度作ってください。"
            case .process(let code): "モデルの計算に失敗しました（\(code)）。"
            case .unfinished: "AI の出力が長すぎて終わりませんでした。もう一度作ってください。"
            }
        }
    }

    struct Options: Sendable {
        var temperature: Float = 0.1
        var topK: Int32 = 50
        var repeatPenalty: Float = 1.1
        /// 考える長さの上限。0 なら考えずに書く。
        /// 上限がないと、1.7B のモデルは下書きを繰り返して答えに進まないことがある。
        var thinkingTokens = 2000
        var answerTokens = 4000
        /// 途中まで書いた答えを見て、もう十分なら true を返す
        var isFinished: @Sendable (String) -> Bool = { _ in false }
    }

    #if canImport(llama)
    static let isAvailable = true
    #else
    static let isAvailable = false
    #endif

    private static let queue = DispatchQueue(label: "llama", qos: .userInitiated)

    /// 考えた過程を除いた、答えの部分だけを返す
    static func generate(
        model: URL, prompt: Prompt, options: Options, control: GenerationControl,
        progress: @escaping @Sendable (GenerationProgress) -> Void
    ) async throws -> String {
        #if canImport(llama)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try LlamaSession.run(model: model, prompt: prompt, options: options, control: control, progress: progress) })
            }
        }
        #else
        throw Failure.unavailable
        #endif
    }
}

#if canImport(llama)
import llama
import Metal

private enum LlamaSession {
    private static let batchSize = 512

    static func run(
        model url: URL, prompt: Prompt, options: LlamaRunner.Options, control: GenerationControl,
        progress: (GenerationProgress) -> Void
    ) throws -> String {
        progress(.loading)
        llama_log_set({ level, text, _ in
            if level == GGML_LOG_LEVEL_ERROR, let text { FileHandle.standardError.write(Data(String(cString: text).utf8)) }
        }, nil)
        llama_backend_init()
        defer { llama_backend_free() }

        guard let model = load(url), let vocab = llama_model_get_vocab(model) else { throw LlamaRunner.Failure.load }
        defer { llama_model_free(model) }

        let thinks = options.thinkingTokens > 0
        let text = """
            <|startoftext|><|im_start|>system
            \(clean(prompt.system))<|im_end|>
            <|im_start|>user
            \(clean(prompt.user))<|im_end|>
            <|im_start|>assistant
            \(thinks ? "<think>\n" + prompt.thinking : "<think></think>")
            """
        let tokens = tokenize(vocab, text)

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(tokens.count + options.thinkingTokens + options.answerTokens + 64)
        contextParams.n_batch = UInt32(batchSize)
        contextParams.n_ubatch = UInt32(batchSize)
        let threads = Int32(min(4, max(2, ProcessInfo.processInfo.activeProcessorCount - 2)))
        contextParams.n_threads = threads
        contextParams.n_threads_batch = threads
        // 近くだけを見る層の記憶を必要な分に絞り、メモリを約半分にする
        contextParams.swa_full = false
        guard let context = llama_init_from_model(model, contextParams), let batch = llama_batch_ext_init(context) else {
            throw LlamaRunner.Failure.memory
        }
        defer {
            llama_batch_ext_free(batch)
            llama_free(context)
        }

        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw LlamaRunner.Failure.memory }
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(options.topK))
        llama_sampler_chain_add(sampler, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, options.repeatPenalty, 0, 0))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(options.temperature))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))

        var position: llama_pos = 0
        /// 続きの単語を読ませ、最後の単語の次を選べるようにする
        func feed(_ tokens: ArraySlice<llama_token>) throws {
            try control.checkpoint()
            llama_batch_ext_clear(batch)
            for index in tokens.indices {
                let entry = llama_batch_ext_add_token(batch, 0, tokens[index])
                guard entry >= 0 else { throw LlamaRunner.Failure.process(entry) }
                _ = llama_batch_ext_set_pos(batch, entry, &position)
                _ = llama_batch_ext_set_output_logits(batch, entry, index == tokens.indices.last)
                position += 1
            }
            let status = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard status == 0 else { throw LlamaRunner.Failure.process(status) }
        }

        for start in stride(from: 0, to: tokens.count, by: batchSize) {
            progress(.reading(Double(start) / Double(tokens.count)))
            try feed(tokens[start..<min(start + batchSize, tokens.count)])
        }

        if thinks {
            var count = 0
            while true {
                let token = llama_sampler_sample(sampler, context, -1)
                if count >= options.thinkingTokens || llama_vocab_is_eog(vocab, token) {
                    // 考えるのを打ち切って、答えを書かせる
                    try feed(tokenize(vocab, "\n</think>\n\n")[...])
                    break
                }
                try feed([token])
                if piece(vocab, token) == Array("</think>".utf8) { break }
                count += 1
                if count % 20 == 0 { progress(.thinking(Double(count) / Double(options.thinkingTokens))) }
            }
        }

        var answer: [UInt8] = []
        for count in 0..<options.answerTokens {
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { return String(decoding: answer, as: UTF8.self) }
            answer += piece(vocab, token)
            if count % 20 == 0 {
                let text = String(decoding: answer, as: UTF8.self)
                if options.isFinished(text) { return text }
                progress(.writing(text.count))
            }
            try feed([token])
        }
        throw LlamaRunner.Failure.unfinished
    }

    private static func load(_ url: URL) -> OpaquePointer? {
        var params = llama_model_default_params()
        // A13 以前の GPU は必要な計算に対応していないので、CPU だけを使う
        if MTLCreateSystemDefaultDevice()?.supportsFamily(.apple7) == true {
            params.n_gpu_layers = -1
            return llama_model_load_from_file(url.path, params)
        }
        params.n_gpu_layers = 0
        var noDevices: [ggml_backend_dev_t?] = [nil]
        return noDevices.withUnsafeMutableBufferPointer { devices in
            params.devices = devices.baseAddress
            return llama_model_load_from_file(url.path, params)
        }
    }

    /// 文字起こしに紛れた制御用の記号で、指示が書き換わらないようにする
    private static func clean(_ text: String) -> String {
        text.replacing(#/<\|[A-Za-z_]+\|>|<\/?think>/#, with: "")
    }

    private static func tokenize(_ vocab: OpaquePointer, _ text: String) -> [llama_token] {
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 8)
        let count = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), false, true)
        return Array(tokens.prefix(Int(max(count, 0))))
    }

    private static func piece(_ vocab: OpaquePointer, _ token: llama_token) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, true)
        if count < 0 {
            buffer = [CChar](repeating: 0, count: Int(-count))
            count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, true)
        }
        return buffer.prefix(Int(max(count, 0))).map { UInt8(bitPattern: $0) }
    }
}
#endif
