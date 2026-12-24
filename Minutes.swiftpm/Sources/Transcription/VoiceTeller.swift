import Foundation

/// 録音の中の発言を聞いて、声の主を見分けるための声紋を作る
enum VoiceTeller {
    private static let queue = DispatchQueue(label: "voice-teller", qos: .userInitiated)
    /// まとめて計算する発言の数
    private static let group = 24

    /// spans は、発言の始まりと終わり（秒）。声が短すぎるものは nil になる。weights は voices.gguf。
    static func listen(
        _ url: URL, to spans: [ClosedRange<Double>], weights: URL, control: GenerationControl, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [VoiceGroups.Voice?] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    try autoreleasepool { try listen(url, spans, weights, control, progress) }
                })
            }
        }
    }

    /// 発言の始まりと終わりに少し余裕を持たせた、聞く所。となりの発言には入らない。
    static func spans(of times: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        let margin = 0.2
        return times.indices.map { index -> ClosedRange<Double> in
            let time = times[index]
            let before = index > 0 ? times[index - 1].upperBound : 0
            let after = index + 1 < times.count ? times[index + 1].lowerBound : time.upperBound + margin
            let start = max(0, min(time.lowerBound, max(time.lowerBound - margin, before)))
            let end = max(time.upperBound, min(time.upperBound + margin, after))
            return start...max(start, end)
        }
    }

    /// 先生が続けて話している所。となりの人の発言との境目は、間（ま）の真ん中にする。長い間は含めない。
    static func stretches(of speakers: [VoiceGroups.Speaker?], in pieces: [SpeechEngine.Piece]) -> [Range<Double>] {
        let margin = 0.5, longest = 3.0
        // 短くて声を見分けられなかった発言は、前後がどちらも先生なら、先生のものとみなす
        var isTeacher = speakers.map { $0 == .teacher }
        for index in speakers.indices where speakers[index] == nil {
            let next: VoiceGroups.Speaker? = speakers[index...].first { $0 != nil } ?? nil
            isTeacher[index] = index > 0 && isTeacher[index - 1] && next == .teacher
        }
        var found: [Range<Double>] = [], first: Int?
        for index in pieces.indices where isTeacher[index] {
            let start = first ?? index, isLast = index + 1 == pieces.count
            if !isLast, isTeacher[index + 1], pieces[index + 1].start - pieces[index].end <= longest {
                first = start
                continue
            }
            first = nil
            let before = start > 0 ? (pieces[start - 1].end + pieces[start].start) / 2 : 0
            let after = isLast ? .infinity : (pieces[index].end + pieces[index + 1].start) / 2
            let lower = max(pieces[start].start - margin, before), upper = min(pieces[index].end + margin, after)
            if lower < upper { found.append(lower..<upper) }
        }
        return found
    }

    /// 先生の声の見本にできる、2 秒より長い発言
    static func samples(of speakers: [VoiceGroups.Speaker?], in pieces: [SpeechEngine.Piece]) -> [Range<Double>] {
        zip(speakers, pieces).filter { $0 == .teacher && $1.end - $1.start >= 2 }.map { max($1.start - 0.2, 0)..<$1.end }
    }

    /// 聞き直した後の発言 new に、同じ時刻の前の発言 old から、話した人を引き継ぐ
    static func carry(_ speakers: [VoiceGroups.Speaker?], from old: [SpeechEngine.Piece], to new: [SpeechEngine.Piece]) -> [VoiceGroups.Speaker?] {
        guard !old.isEmpty else { return new.map { _ in nil } }
        var first = 0
        return new.map { piece -> VoiceGroups.Speaker? in
            while first + 1 < old.count, old[first].end <= piece.start { first += 1 }
            // 重なりがいちばん長いもの。重なっていなければ、いちばん近いもの。
            var best = max(first - 1, 0), longest = -Double.infinity
            for index in best..<old.count {
                let shared = min(old[index].end, piece.end) - max(old[index].start, piece.start)
                if shared > longest { (best, longest) = (index, shared) }
                if old[index].start >= piece.end { break }
            }
            return speakers[best]
        }
    }

    private static func listen(
        _ url: URL, _ spans: [ClosedRange<Double>], _ weights: URL, _ control: GenerationControl, _ progress: (Double) -> Void
    ) throws -> [VoiceGroups.Voice?] {
        let rate = Double(AudioWindow.sampleRate), audio = try AudioWindow(url: url), printer = try VoicePrinter(url: weights)
        var voices = [VoiceGroups.Voice?](repeating: nil, count: spans.count)
        var waiting: [(index: Int, samples: [Float])] = []

        func make() throws {
            try control.checkpoint()
            let ready = waiting
            waiting = []
            let prints = HaasMath.map(ready.count) { printer(ready[$0].samples[...]) }
            for (item, print) in zip(ready, prints) {
                guard let print else { continue }
                let span = spans[item.index]
                voices[item.index] = VoiceGroups.Voice(print: print, seconds: span.upperBound - span.lowerBound)
            }
        }

        let order = spans.indices.sorted { spans[$0].lowerBound < spans[$1].lowerBound }
        for (count, index) in order.enumerated() {
            let span = spans[index], start = Int(span.lowerBound * rate)
            let samples = try audio.samples(start..<start + Int(min(span.upperBound - span.lowerBound, VoicePrinter.longest) * rate))
            if !samples.isEmpty { waiting.append((index, samples)) }
            if waiting.count == group {
                try make()
                progress(Double(count + 1) / Double(spans.count))
            }
        }
        try make()
        return voices
    }
}
