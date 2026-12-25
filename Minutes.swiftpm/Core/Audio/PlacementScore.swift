import Foundation

/// iPad の置き場所ごとの、声の聞こえやすさ
public struct PlacementScore: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    /// 「机の中」など
    public var place: String
    public var date = Date()
    /// 0 から 100
    public var points: Int
    /// 声と、いつも鳴っている音との差（dB）
    public var difference: Float
    /// 決めた文を読んだ時に、文字起こしが合っていた割合。読まなかった時は nil。
    public var reading: Double?

    /// 試す時に読む文
    public static let sentence = "今日は、光の反射と屈折について勉強します。教科書の百四十二ページを開いてください。"

    /// levels は、length 秒ごとの音の大きさ（dB）。heard は、文字起こしの結果。
    public init(place: String, levels: [Float], length: Double, heard: String?) {
        let sorted = levels.sorted()
        let difference = sorted.isEmpty ? 0 : sorted[sorted.count * 9 / 10] - sorted[sorted.count / 10]
        let clear = PlacementScore.points(difference)
        let reading = heard.map(PlacementScore.match)
        // 全く違う文なら、読まずに、授業や話し声を録ったと考える
        let isRead = reading.map { $0 >= 0.3 } ?? false
        self.place = place
        self.difference = difference
        self.reading = isRead ? reading : nil
        points = isRead ? Int((clear * 0.4 + (reading ?? 0) * 100 * 0.6).rounded()) : Int(clear.rounded())
    }

    /// 声と雑音の差を点数にする。本物の教室の響きと雑音を足した声で、文字起こしの間違いの増え方を測って決めた。
    public static func points(_ difference: Float) -> Double {
        let table: [(difference: Double, points: Double)] = [(4, 0), (8, 20), (12, 45), (16, 65), (21, 85), (28, 95), (34, 100)]
        let value = Double(difference)
        guard let first = table.first, let last = table.last, value > first.difference else { return 0 }
        guard value < last.difference else { return last.points }
        for (low, high) in zip(table, table.dropFirst()) where value < high.difference {
            return low.points + (high.points - low.points) * (value - low.difference) / (high.difference - low.difference)
        }
        return last.points
    }

    /// 決めた文と、どれくらい同じか（0 から 1）
    static func match(_ heard: String) -> Double {
        let expected = letters(sentence), found = letters(heard)
        guard !found.isEmpty else { return 0 }
        return max(0, 1 - Double(distance(expected, found)) / Double(expected.count))
    }

    /// 句読点と、数字の書き方の違いは見ない
    private static func letters(_ text: String) -> [Character] {
        let plain = text.folding(options: .widthInsensitive, locale: nil).replacingOccurrences(of: "142", with: "百四十二")
        return plain.filter { $0.isLetter || $0.isNumber }.map { $0 }
    }

    /// 1 文字ずつ直して同じにするのに、何文字直すか
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, right) in b.enumerated() {
                let new = min(row[j + 1] + 1, row[j] + 1, diagonal + (left == right ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = new
            }
        }
        return row[b.count]
    }

    public var advice: String {
        switch points {
        case 80...: "よく聞こえます。"
        case 60..<80: "聞こえますが、小さい声は聞き落とすことがあります。"
        case 40..<60: "聞き間違いが増えます。もっと近くか、上に物がない所に置いてください。"
        default: "ほとんど聞こえません。別の所に置いてください。"
        }
    }
}
