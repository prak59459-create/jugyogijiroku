import Foundation
import Testing
@testable import MinutesTyping

private let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Minutes.swiftpm/Sources/Resources/kana.dictionary")

@Suite struct RomajiTests {
    @Test func turnsRomajiIntoKana() {
        let samples: [String: String] = [
            "konnnichiha": "こんにちは", "gakkou": "がっこう", "kyoukasho": "きょうかしょ", "shukudai": "しゅくだい", "syukudai": "しゅくだい",
            "jugyou": "じゅぎょう", "zyugyou": "じゅぎょう", "ennsyuu": "えんしゅう", "kan'i": "かんい", "kinyuu": "きにゅう", "kinnyuu": "きんゆう",
            "matcha": "まっちゃ", "thisshu": "てぃっしゅ", "fairu": "ふぁいる", "vaiorin": "ゔぁいおりん", "no-to": "のーと", "sou,desu.": "そう、です。",
            "xtu": "っ", "ltu": "っ", "wo": "を", "di-zeru": "ぢーぜる", "dhi-zeru": "でぃーぜる",
        ]
        for (romaji, kana) in samples {
            let (result, rest) = Romaji.convert(romaji)
            #expect(result + Romaji.finished(rest) == kana, "\(romaji)")
        }
    }

    @Test func keepsUnfinishedLetters() {
        for (romaji, kana, rest) in [("kan", "か", "n"), ("sh", "", "sh"), ("gakk", "がっ", "k"), ("a", "あ", "")] {
            let result = Romaji.convert(romaji)
            #expect(result.kana == kana, "\(romaji)")
            #expect(result.rest == rest, "\(romaji)")
        }
        #expect(Romaji.finished("n") == "ん")
        #expect(Romaji.finished("ky") == "ky")
        // かなにならない文字は消さない
        let result = Romaji.convert("www")
        #expect(result.kana + result.rest == "www")
    }
}

@Suite struct KanaNumberTests {
    @Test func readsNumbers() {
        let samples: [String: Int] = [
            "さんじゅうご": 35, "ひゃくにじゅう": 120, "せんきゅうひゃくよんじゅうご": 1945, "にせんにじゅうろく": 2026, "さんびゃくろくじゅうご": 365,
            "じゅうし": 14, "にじゅうく": 29, "じゅう": 10, "ひゃく": 100, "いちまん": 10_000, "いちおくにせんまん": 120_000_000, "ろっぴゃく": 600,
        ]
        for (reading, value) in samples { #expect(KanaNumber.value(of: Array(reading)[...]) == value, "\(reading)") }
        // 数ではないもの、ほかの語と紛らわしいもの
        for reading in ["さん", "せん", "せんし", "ぜんご", "じゅうじか", "にほん", "しろく", "くじゅう", "まんいち"] {
            #expect(KanaNumber.value(of: Array(reading)[...]) == nil, "\(reading)")
        }
    }

    @Test func writesNumbers() {
        #expect(KanaNumber.arabic(1945) == "1945")
        #expect(KanaNumber.arabic(20_000) == "2万")
        #expect(KanaNumber.arabic(300_000_000) == "3億")
        #expect(KanaNumber.kanji(35) == "三十五")
        #expect(KanaNumber.kanji(1945) == "千九百四十五")
        #expect(KanaNumber.kanji(11_010) == "一万千十")
    }
}

@Suite struct KanaConverterTests {
    private let dictionary: KanaDictionary

    init() throws { dictionary = try KanaDictionary(url: file) }

    private func texts(_ reading: String, _ converter: inout KanaConverter) -> [String] { converter.candidates(for: reading).map { $0.text } }

    /// 今の科目の用語は、打ち終わる前から先に出す
    @Test func offersTermsFirst() {
        var converter = KanaConverter(dictionary: dictionary)
        converter.terms = [.init(reading: "くっせつかく", text: "屈折角"), .init(reading: "こうごうせい", text: "光合成")]
        let unfinished = texts("くっせ", &converter), whole = texts("こうごうせい", &converter), other = texts("りか", &converter)
        #expect(unfinished.prefix(2).contains("屈折角"))
        #expect(whole.first == "光合成" && whole.filter { $0 == "光合成" }.count == 1)
        #expect(other.first == "理科" && !other.contains("屈折角"))
    }

    /// 期待する結果は、同じ計算を Python で行って確かめたもの
    @Test func convertsClassroomSentences() {
        let samples: [String: String] = [
            "ひかりのはんしゃのほうそくをおぼえる": "光の反射の法則を覚える",
            "らいしゅうのげつようびまでにていしゅつ": "来週の月曜日までに提出",
            "こんでんえいねんしざいほう": "墾田永年私財法",
            "りか": "理科",
            "すうがくのわーく": "数学のワーク",
            "にゅうしゃかくとはんしゃかくはひとしい": "入射角と反射角は等しい",
            "じっけんれぽーとをかく": "実験レポートを書く",
            "たんごてすとのなおし": "単語テストの直し",
            "せんせいがてすとにでるといっていた": "先生がテストに出ると言っていた",
            "つぎのじゅぎょうでじょうぎをもってくる": "次の授業で定規を持ってくる",
            "しゅくだいをわすれないようにする": "宿題を忘れないようにする",
            "こうごうせいにひつようなもの": "光合成に必要なもの",
            "にじかんすうのぐらふ": "二次関数のグラフ",
            "いんすうぶんかい": "因数分解",
            "かまくらばくふ": "鎌倉幕府",
            "みなもとのよりとも": "源頼朝",
            "ふらんすかくめい": "フランス革命",
            "かんけいだいめいし": "関係代名詞",
            "げんざいかんりょうけい": "現在完了形",
            "さんかくけいのごうどうじょうけん": "三角形の合同条件",
            "しょうめいもんだいをとく": "証明問題を解く",
            "おうようもんだいがむずかしい": "応用問題が難しい",
            "じょうほうのじゅぎょう": "情報の授業",
            "ぷろぐらみんぐ": "プログラミング",
            "きまつてすとのはんい": "期末テストの範囲",
            "ちゅうかんてすと": "中間テスト",
            "あしたのもちもの": "明日の持ち物",
            "こくごのかんじてすと": "国語の漢字テスト",
            "ぶんぽうのもんだいしゅう": "文法の問題集",
            "かんさつきろくをまとめる": "観察記録をまとめる",
            "とつれんずのしょうてんきょり": "凸レンズの焦点距離",
            "ぜんはんしゃがおきるじょうけん": "全反射が起きる条件",
            "せいぶつのさいぼうぶんれつ": "生物の細胞分裂",
            "ここはだいじ": "ここは大事",
            "もういちどふくしゅうする": "もう一度復習する",
            "やまだせんせいのじゅぎょう": "山田先生の授業",
            "のーとをていしゅつする": "ノートを提出する",
            "すいようびのよじかんめ": "水曜日の四時間目",
            "まちがえたもんだいをときなおす": "間違えた問題を解き直す",
            "じゅけんべんきょう": "受験勉強",
            "せかいしのねんごうをあんきする": "世界史の年号を暗記する",
            "かがくはんのうしき": "化学反応式",
            "でんりゅうとでんあつのかんけい": "電流と電圧の関係",
            "てんきがよいのでさんぽにいきましょう": "天気が良いので散歩に行きましょう",
            "わたしのなまえはなかのです": "私の名前は中野です",
            "さんじゅうごど": "35度",
            "ひゃくにじゅうぺーじ": "120ページ",
            "きょうかしょのひゃくにじゅうぺーじ": "教科書の120ページ",
            "せんきゅうひゃくよんじゅうごねん": "1945年",
            "にせんにじゅうろくねん": "2026年",
            "じゅうにがつにじゅうににち": "12月22日",
            "ななひゃくよんじゅうさんねん": "743年",
            "ろくじゅうてんまんてん": "60点満点",
            "ひゃくてん": "100点",
            "じゅうじさんじゅっぷん": "10時30分",
            "じゅうぶんなじかん": "十分な時間",
            "せんせいがきた": "先生が来た",
            "にじゅうろくぺーじまで": "26ページまで",
            "さんじゅうにんのくらす": "30人のクラス",
            "ごじゅっぷんのじゅぎょう": "50分の授業",
            "さんびゃくぐらむ": "300グラム",
            "わーくのじゅうにぺーじからじゅうごぺーじ": "ワークの12ページから15ページ",
            "いちまんえん": "1万円",
            "じゅうよっか": "十四日",
            "ひゃくにんいっしゅ": "百人一首",
            "にじゅうまる": "二重丸",
            "さんかくけい": "三角形",
            "じゅうじか": "十字架",
            "ごじゅうおん": "五十音",
            "よんじゅうにちかん": "40日間",
        ]
        var converter = KanaConverter(dictionary: dictionary)
        for (reading, text) in samples {
            let found = texts(reading, &converter)
            #expect(found.first == text, "\(reading): \(found.prefix(5))")
        }
    }

    @Test func offersOtherWritings() {
        var converter = KanaConverter(dictionary: dictionary)
        let words = texts("こうえん", &converter)
        for text in ["公園", "講演", "公演", "後援", "こうえん", "コウエン"] { #expect(words.contains(text), "\(text)") }
        // 長い文は、前の文節だけを選ぶこともできる
        let candidates = converter.candidates(for: "きょうかしょをよむ")
        for (text, length) in [("教科書を", 7), ("教科書", 6)] {
            let found = candidates.first { $0.text == text }
            #expect(found?.length == length, "\(text)")
        }
    }

    @Test func predictsWhileTyping() {
        var converter = KanaConverter(dictionary: dictionary)
        let program = converter.candidates(for: "ぷろぐら").first { $0.text == "プログラム" }
        #expect(program?.length == 4)
        let nothing = texts("", &converter)
        #expect(nothing.isEmpty)
        // 辞書にない文字があっても、打ったものは残る
        let odd = texts("ゔゎゎ", &converter)
        #expect(odd.contains("ゔゎゎ"))
    }

    @Test func remembersChoices() throws {
        var converter = KanaConverter(dictionary: dictionary)
        let candidate = try #require(converter.candidates(for: "こうえん").first { $0.text == "後援" })
        converter.memory.learn(candidate.words)
        let chosen = texts("こうえん", &converter)
        #expect(chosen.first == "後援")
        // 辞書にない書き方も覚え、途中まで打つと出てくる
        converter.memory.learn([.init(reading: "とうぶんき", text: "等分器")])
        let whole = texts("とうぶんき", &converter), part = texts("とうぶ", &converter)
        #expect(whole.first == "等分器")
        #expect(part.contains("等分器"))
        // 覚えたものは、保存して読み直しても同じ
        let data = try JSONEncoder().encode(converter.memory.words)
        let memory = TypingMemory(try JSONDecoder().decode([TypingMemory.Word].self, from: data))
        #expect(memory.texts(for: "とうぶんき") == ["等分器"])
    }

    /// 1 文字足すたびに計算しても、まとめて計算しても同じ
    @Test func givesTheSameResultLetterByLetter() {
        let reading = "きょうかしょのひゃくにじゅうぺーじ"
        var slow = KanaConverter(dictionary: dictionary), fast = slow
        for count in 1...reading.count { _ = slow.candidates(for: String(reading.prefix(count))) }
        _ = slow.candidates(for: "きょうかしょをよむ")
        let first = texts(reading, &slow), second = texts(reading, &fast)
        #expect(first.first == second.first)
        #expect(Set(first) == Set(second))
    }
}

@Suite struct ComposerTests {
    private func makeComposer() throws -> Composer { Composer(converter: KanaConverter(dictionary: try KanaDictionary(url: file))) }

    /// ローマ字を打つ。途中で決まった文字を返す。
    private func enter(_ text: String, into composer: inout Composer) -> String {
        var done = ""
        for character in text { done += composer.add(character, asRomaji: true) }
        return done
    }

    @Test func showsKanaWhileTyping() throws {
        var composer = try makeComposer()
        var done = enter("kyoukash", into: &composer)
        #expect(composer.text == "きょうかsh")
        done += enter("o", into: &composer)
        #expect(composer.text == "きょうかしょ")
        #expect(done == "")
        composer.deleteLast()
        #expect(composer.text == "きょうかし")
        done = composer.confirm()
        #expect(done == "きょうかし")
        #expect(composer.isEmpty)
    }

    @Test func choosesWithTheSpaceKey() throws {
        var composer = try makeComposer()
        _ = enter("kyoukasho", into: &composer)
        var found = composer.selectNext()
        #expect(found)
        #expect(composer.text == "教科書")
        // 選んだまま次を打つと、それに決まる
        let done = enter("wo", into: &composer)
        #expect(done == "教科書")
        #expect(composer.text == "を")
        // 選び直したい時は、消すキーでかなに戻る
        found = composer.selectNext()
        #expect(found)
        composer.deleteLast()
        #expect(composer.text == "を")
        #expect(composer.selected == nil)
    }

    @Test func convertsPartOfTheText() throws {
        var composer = try makeComposer()
        _ = enter("kyoukashowoyomu", into: &composer)
        let index = try #require(composer.candidates.firstIndex { $0.text == "教科書" })
        let first = composer.choose(index)
        #expect(first == "教科書")
        #expect(composer.text == "をよむ")
        let rest = composer.confirm()
        #expect(rest == "をよむ")
    }

    @Test func finishesTheLastN() throws {
        var composer = try makeComposer()
        _ = enter("nihon", into: &composer)
        #expect(composer.text == "にほn")
        #expect(composer.candidates.first?.text == "日本")
        _ = composer.selectNext()
        var done = composer.confirmSelected()
        #expect(done == "日本")
        #expect(composer.isEmpty)
        _ = enter("hon", into: &composer)
        done = composer.confirm()
        #expect(done == "ほん")
    }

    /// 「ん」を n と打つ人も nn と打つ人もいるので、「んい」と「んに」は意味の通る方にする
    @Test func readsDoubleN() throws {
        let samples: [(romaji: String, kana: String, text: String)] = [
            ("konnichiha", "こんにちは", "こんにちは"), ("konnnichiha", "こんにちは", "こんにちは"), ("minna", "みんな", "みんな"), ("onna", "おんな", "女"),
            ("gennin", "げんいん", "原因"), ("tanni", "たんい", "単位"), ("rennai", "れんあい", "恋愛"), ("kinnyuu", "きんゆう", "金融"),
            ("sannensei", "さんねんせい", "3年生"), ("sannnensei", "さんねんせい", "3年生"), ("annai", "あんない", "案内"), ("hannnou", "はんのう", "反応"),
            ("tesutohanni", "てすとはんい", "テスト範囲"),
        ]
        var composer = try makeComposer()
        for (romaji, kana, text) in samples {
            _ = enter(romaji, into: &composer)
            #expect(composer.candidates.first?.text == text, "\(romaji)")
            let done = composer.confirm()
            #expect(done == kana, "\(romaji)")
        }
        // どちらの意味も通る時は、もう一方も 2 番目に出る
        _ = enter("hannin", into: &composer)
        #expect(composer.text == "はんにn")
        #expect(composer.candidates.prefix(2).map { $0.text } == ["犯人", "班員"])
        let done = composer.choose(1)
        #expect(done == "班員")
        #expect(composer.isEmpty)
        // 消したら、見えている方の読みに決まる
        _ = enter("genni", into: &composer)
        composer.deleteLast()
        #expect(composer.text == "げん")
    }

    @Test func changesVoicedMarks() throws {
        var composer = try makeComposer()
        _ = composer.add(Character("は"), asRomaji: false)
        composer.modifyLast()
        #expect(composer.text == "ば")
        composer.modifyLast()
        #expect(composer.text == "ぱ")
        _ = composer.add(Character("つ"), asRomaji: false)
        composer.modifyLast()
        #expect(composer.text == "ぱっ")
    }

    @Test func worksWithoutTheDictionary() {
        var composer = Composer()
        _ = enter("kana", into: &composer)
        let found = composer.selectNext()
        #expect(!found)
        let done = composer.confirm()
        #expect(done == "かな")
    }
}
