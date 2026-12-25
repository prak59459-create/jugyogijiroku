import CoreGraphics
import Foundation
import Vision

/// 手で書いた字の画像を、文字の候補にする。iPadOS に入っている文字の読み取りを使うので、圏外でも動く。
public enum HandwritingReader {
    private static let queue = DispatchQueue(label: "handwriting", qos: .userInitiated)

    /// 白い紙に黒い線で書いた画像を渡す。1、2 文字だけの時は isShort。
    public static func candidates(in image: CGImage, isShort: Bool) async -> [String] {
        (try? await queue.run { find(in: image, isShort: isShort) }) ?? []
    }

    private static func find(in image: CGImage, isShort: Bool) -> [String] {
        var found: [String] = []
        // 短いものは文字の行と見てもらえないことがあるので、同じものを 3 つ並べたものも読ませる
        if isShort { found = read(sheet(image, copies: 3)).compactMap { unit(of: $0) } }
        found += read(sheet(image, copies: 1))
        return withLookalikes(found)
    }

    /// 3 つ並べたものを読んだ文から、1 つ分を取り出す。「光合光合光合」なら「光合」。
    public static func unit(of text: String) -> String? {
        let letters: [Character] = text.filter { !$0.isWhitespace }
        let third = letters.count / 3
        if third > 0, letters.count == third * 3, letters[..<third] == letters[third..<(third * 2)], letters[..<third] == letters[(third * 2)...] {
            return String(letters[..<third])
        }
        // 1 つだけ読み間違えた時は、多い方の字にする
        guard letters.count <= 4 else { return nil }
        return letters.first { letter in letters.filter { $0 == letter }.count > 1 }.map { String($0) }
    }

    /// 同じ形に見える、かなと漢字も候補に足す。前の方ほど確か。
    static func withLookalikes(_ texts: [String]) -> [String] {
        var result: [String] = []
        func add(_ text: String) {
            let text = text.replacingOccurrences(of: " ", with: "")
            if !text.isEmpty, !result.contains(text) { result.append(text) }
        }
        for text in texts {
            add(text)
            guard text.count == 1, let group = lookalikes.first(where: { $0.contains(text) }) else { continue }
            for letter in group.map({ String($0) }) where letter != text { add(letter) }
        }
        return Array(result.prefix(24))
    }

    /// 1 行に同じ字を並べる時に、どれか 1 つが選ばれるもの
    private static let lookalikes: [String] = ["カ力", "ロ口", "ニ二", "ハ八", "タ夕", "エ工", "ト卜", "ー一", "チ千", "オ才", "ミ三", "へヘ", "リり", "ム厶", "セ七", "ヌ又", "イ亻", "メ乂"]

    /// 白い紙の中に、字を横に並べる
    public static func sheet(_ image: CGImage, copies: Int) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return nil }
        let side: CGFloat = 120, gap: CGFloat = 24
        let ratio = side / CGFloat(max(image.width, image.height))
        // 横に長い時は、高さに合わせる
        let scale = image.width > image.height ? min(side / CGFloat(image.height), 1200 / CGFloat(image.width)) : ratio
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        let total = CGSize(width: CGFloat(copies) * (width + gap) + gap * 3, height: height + gap * 4)
        guard let context = CGContext(
            data: nil, width: Int(total.width), height: Int(total.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: total))
        context.interpolationQuality = .high
        for index in 0..<copies {
            context.draw(image, in: CGRect(x: gap * 2 + CGFloat(index) * (width + gap), y: gap * 2, width: width, height: height))
        }
        return context.makeImage()
    }

    /// 1 行なら候補を確かな順に、2 行以上なら上からつなげた 1 つを返す
    private static func read(_ image: CGImage?) -> [String] {
        guard let image else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP"]
        // 1 文字の時に、よくある言葉へ直されないようにする
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return [] }
        let lines = (request.results ?? []).sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
        guard lines.count > 1 else { return (lines.first?.topCandidates(10) ?? []).map(\.string) }
        return [lines.compactMap { $0.topCandidates(1).first?.string }.joined()]
    }
}
