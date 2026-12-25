import Foundation

/// 外に送る文章の名前と連絡先を「［名前1］」のような印に置き換え、戻ってきた文章では元に戻す。
/// 印の番号は使い回さない。使い回すと、前に送った文章が別の人の名前に戻ってしまう。
public struct NameBook: Codable, Equatable {
    public struct Entry: Codable, Equatable, Identifiable {
        public var number: Int
        public var text: String
        /// false は伏せるのをやめた名前。送信済みの文章を元に戻すために残す。
        public var active = true
        /// 自動で見つけたもの
        public var detected = false

        public init(number: Int, text: String, active: Bool = true, detected: Bool = false) {
            self.number = number
            self.text = text
            self.active = active
            self.detected = detected
        }
        public var id: Int { number }
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    // MARK: 登録

    public mutating func add(_ text: String, detected: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("［"), !text.contains("］") else { return }
        if let index = entries.firstIndex(where: { $0.text == text }) {
            // 自動検出では、利用者が外した名前を元に戻さない
            if !detected { entries[index].active = true; entries[index].detected = false }
            return
        }
        entries.append(Entry(number: entries.count + 1, text: text, detected: detected))
    }

    public mutating func remove(_ number: Int) {
        guard let index = entries.firstIndex(where: { $0.number == number }) else { return }
        entries[index].active = false
    }

    /// 前の名簿に、新しい名簿にだけある名前を足したもの。送信済みの文章に合うよう、番号は前の名簿のままにする。
    public func merged(with new: NameBook) -> NameBook {
        // どちらかがもう一方の続きなら、そのまま使える
        let isSame = zip(entries, new.entries).allSatisfy { $0.text == $1.text }
        if isSame { return new.entries.count >= entries.count ? new : self }
        var book = self
        for entry in new.entries where !entries.contains(where: { $0.text == entry.text }) {
            book.add(entry.text, detected: entry.detected)
            if !entry.active, let number = book.entries.last?.number { book.remove(number) }
        }
        return book
    }

    // MARK: 置き換え

    private static let honorifics = "さん|くん|君|ちゃん|様|先生"

    public func mask(_ text: String) -> String {
        // 長い名前を先に置き換え、「田中」が「田中山」の一部を変えるのを防ぐ
        entries.filter(\.active).sorted { $0.text.count > $1.text.count }.reduce(text) { result, entry in
            let mark = "［名前\(entry.number)］"
            guard entry.text.count == 1 else { return result.replacingOccurrences(of: entry.text, with: mark) }
            // 「林」のような1文字の名字は「森林」などと区別できないので、敬称が続く時だけ置き換える
            let pattern = NSRegularExpression.escapedPattern(for: entry.text) + "(?=\(NameBook.honorifics))"
            return result.replacingOccurrences(of: pattern, with: mark, options: .regularExpression)
        }
    }

    public func unmask(_ text: String) -> String {
        guard text.contains("名前") else { return text }
        var result = ""
        var rest = Substring(text)
        while let match = rest.firstMatch(of: #/[［\[]名前\s*([0-9０-９]+)[］\]]/#) {
            result += String(rest[..<match.range.lowerBound])
            let digits = String(match.1).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? ""
            let entry = entries.first { $0.number == Int(digits) }
            result += entry?.text ?? String(match.0)
            rest = rest[match.range.upperBound...]
        }
        return result + String(rest)
    }

    // MARK: 自動検出

    /// 敬称の前にあっても個人名ではない語
    private static let notNames: Set<String> = [
        "皆", "父", "母", "兄", "姉", "弟", "妹", "祖父", "祖母", "叔父", "叔母", "伯父", "伯母", "娘", "息子", "孫", "子", "赤",
        "奥", "客", "嫁", "婿", "旦那", "主人", "店員", "駅員", "係", "担当", "医者", "業者", "農家", "漁師", "大工", "職人",
        "生徒", "学生", "先輩", "後輩", "患者", "受験生", "神", "仏", "王", "殿", "姫", "諸", "同", "何", "誰", "相手", "本人",
        "担任", "副担任", "校長", "教頭", "顧問", "国語", "数学", "理科", "社会", "英語", "音楽", "美術", "体育", "保健", "技術", "家庭", "情報", "専門",
    ]

    /// 「田中さん」のように敬称の付いた語、メールアドレス、電話番号を見つけて登録する。
    public mutating func detect(in text: String) {
        for match in text.matches(of: #/((?:[\p{Script=Han}々ヶ]{1,4})|(?:[\p{Script=Katakana}ー]{2,8}))(?:さん|くん|君|ちゃん|先生)/#) {
            let name = String(match.1)
            if NameBook.notNames.contains(name) || name.hasSuffix("屋") || name.hasSuffix("者") || name.hasSuffix("員") { continue }
            add(name, detected: true)
        }
        for match in text.matches(of: #/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/#) { add(String(match.0), detected: true) }
        for match in text.matches(of: #/0[0-9]{1,4}-[0-9]{1,4}-[0-9]{4}/#) { add(String(match.0), detected: true) }
    }
}
