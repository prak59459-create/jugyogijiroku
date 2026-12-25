import Foundation

/// 外に送る文に、伏せていない名前が残っていないかを探す。
/// 「さん」などが付かない呼び方は自動では伏せられないので、よくある名字の一覧と比べて、送る前に見てもらう。
public enum NameHunter {
    public struct Finding: Equatable, Identifiable, Sendable {
        public var name: String
        public var count: Int
        public var id: String { name }
    }

    /// 前後が漢字でない所にある名字。多い順。ignoring は、名前ではないと分かっている言葉。
    public static func leftovers(in text: String, ignoring: Set<String> = []) -> [Finding] {
        let letters = Array(text)
        var counts: [String: Int] = [:]
        var index = 0
        while index < letters.count {
            guard Letters.isKanji(letters[index]), index == 0 || !Letters.isKanji(letters[index - 1]) else {
                index += 1
                continue
            }
            var end = index
            while end < letters.count, Letters.isKanji(letters[end]) { end += 1 }
            let word = String(letters[index..<end])
            if surnames.contains(word), !ignoring.contains(word) { counts[word, default: 0] += 1 }
            index = end
        }
        return counts.map { Finding(name: $0.key, count: $0.value) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }

    /// 文の中で、名前の所の範囲
    public static func ranges(of names: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for name in names where !name.isEmpty {
            var rest = text.startIndex..<text.endIndex
            while let range = text.range(of: name, range: rest) {
                found.append(range)
                rest = range.upperBound..<text.endIndex
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// 多い名字。地名などとしても使う「山口」「千葉」なども入れ、名前かどうかは利用者が決める。
    static let surnames: Set<String> = Set(rows.flatMap { $0.split(separator: " ").map { String($0) } })

    private static let rows: [String] = [
        "佐藤 鈴木 高橋 田中 伊藤 渡辺 渡邊 渡邉 山本 中村 小林 加藤 吉田 山田 佐々木 山口 松本 井上 木村 斎藤 斉藤 齋藤 齊藤 清水 山崎 池田 橋本",
        "阿部 石川 山下 中島 石井 小川 前田 岡田 長谷川 藤田 後藤 近藤 村上 遠藤 青木 坂本 福田 太田 西村 藤井 金子 岡本 藤原 中野 三浦 原田 中川",
        "松田 竹内 小野 田村 中山 和田 石田 森田 上田 内田 柴田 酒井 宮崎 横山 高木 安藤 宮本 大野 小島 谷口 今井 工藤 高田 増田 丸山 杉山 村田",
        "大塚 新井 小山 平野 藤本 河野 上野 野口 武田 松井 千葉 岩崎 菅原 木下 久保 佐野 野村 松尾 市川 菊地 菊池 杉本 古川 大西 島田 水野 桜井",
        "櫻井 高野 吉川 渡部 山内 西田 飯田 西川 小松 北村 安田 五十嵐 川口 平田 中田 東 馬場 川崎 福島 田口 本田 樋口 川村 久保田 関 中西 岩田",
        "服部 土屋 矢野 荒木 福井 永井 吉村 松岡 黒田 浅野 秋山 川上 大久保 熊谷 望月 小田 永田 川田 川島 辻 須藤 横田 堀 石原 早川 大橋 三宅",
        "内藤 荒井 栗原 尾崎 小池 松村 岡崎 小沢 大島 松浦 片山 白石 中尾 松永 小西 北川 石橋 小原 浜田 岡 西山 吉岡 堀内 横井 黒木 奥村 宮田 池上",
        "関口 田辺 田島 菅野 上原 堀田 松下 平井 成田 篠原 大谷 藤川 児玉 沢田 塚本 星野 沖田 根本 相馬 神谷 稲垣 河合 樋渡 徳永 大山 大川 小倉",
        "米田 三上 本間 鎌田 前川 今村 杉浦 水谷 須田 森本 岸本 小泉 平山 落合 飯島 青山 津田 吉野 広瀬 廣瀬 古賀 笠原 菅 西尾 川原 白井 石塚 大石",
        "榎本 滝沢 畑中 大森 坂口 高島 高山 山中 山根 八木 荻野 野田 植田 植木 植村 長田 長井 岩本 岩井 桑原 桑田 若林 芦田 梅田 柏木 皆川 向井 安部",
        "安達 足立 吉沢 吉澤 黒川 黒沢 近江 戸田 富田 宇野 宇都宮 奥田 奥山 志村 日高 日野 比嘉 金城 大城 宮城 新垣 島袋 平良 玉城 与那嶺 玉井 都築",
    ]
}
