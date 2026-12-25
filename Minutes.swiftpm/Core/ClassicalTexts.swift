import Foundation

/// よく習う古文と漢文の、本文と今の読み方。授業で読み上げた所を、本文の書き方に直す。
public enum ClassicalTexts {
    public struct Passage: Sendable {
        public var title: String
        /// 句ごとの、本文と読み（ひらがな）
        var phrases: [(text: String, reading: String)]
    }

    public static let passages: [Passage] = [
        passage("枕草子", """
            春はあけぼの。|はるはあけぼの
            やうやう白くなりゆく山ぎは、|ようようしろくなりゆくやまぎわ
            すこしあかりて、|すこしあかりて
            紫だちたる雲の細くたなびきたる。|むらさきだちたるくものほそくたなびきたる
            夏は夜。|なつはよる
            月のころはさらなり、|つきのころはさらなり
            闇もなほ、蛍の多く飛びちがひたる。|やみもなお ほたるのおおくとびちがいたる
            """),
        passage("徒然草", """
            つれづれなるままに、|つれづれなるままに
            日暮らし、|ひぐらし
            硯にむかひて、|すずりにむかいて
            心にうつりゆくよしなし事を、|こころにうつりゆくよしなしごとを
            そこはかとなく書きつくれば、|そこはかとなくかきつくれば
            あやしうこそものぐるほしけれ。|あやしゅうこそものぐるおしけれ
            """),
        passage("平家物語", """
            祇園精舎の鐘の声、|ぎおんしょうじゃのかねのこえ
            諸行無常の響きあり。|しょぎょうむじょうのひびきあり
            沙羅双樹の花の色、|さらそうじゅのはなのいろ
            盛者必衰の理をあらはす。|じょうしゃひっすいのことわりをあらわす
            おごれる人も久しからず、|おごれるひともひさしからず
            ただ春の夜の夢のごとし。|ただはるのよのゆめのごとし
            たけき者もつひには滅びぬ、|たけきものもついにはほろびぬ
            ひとへに風の前の塵に同じ。|ひとえにかぜのまえのちりにおなじ
            """),
        passage("方丈記", """
            ゆく河の流れは絶えずして、|ゆくかわのながれはたえずして
            しかももとの水にあらず。|しかももとのみずにあらず
            淀みに浮かぶうたかたは、|よどみにうかぶうたかたは
            かつ消えかつ結びて、|かつきえかつむすびて
            久しくとどまりたるためしなし。|ひさしくとどまりたるためしなし
            世の中にある人とすみかと、|よのなかにあるひととすみかと
            またかくのごとし。|またかくのごとし
            """),
        passage("竹取物語", """
            今は昔、|いまはむかし
            竹取の翁といふ者ありけり。|たけとりのおきなというものありけり
            野山にまじりて竹を取りつつ、|のやまにまじりてたけをとりつつ
            よろづのことに使ひけり。|よろずのことにつかいけり
            名をば、さぬきの造となむいひける。|なをば さぬきのみやつことなんいいける
            その竹の中に、もと光る竹なむ一筋ありける。|そのたけのなかに もとひかるたけなんひとすじありける
            """),
        passage("源氏物語", """
            いづれの御時にか、|いずれのおおんときにか
            女御、更衣あまたさぶらひたまひける中に、|にょうご こうい あまたさぶらいたまいけるなかに
            いとやむごとなき際にはあらぬが、|いとやんごとなききわにはあらぬが
            すぐれて時めきたまふありけり。|すぐれてときめきたまうありけり
            """),
        passage("土佐日記", """
            男もすなる日記といふものを、|おとこもすなるにっきというものを
            女もしてみむとてするなり。|おんなもしてみんとてするなり
            """),
        passage("おくのほそ道", """
            月日は百代の過客にして、|つきひははくたいのかかくにして
            行きかふ年もまた旅人なり。|ゆきかうとしもまたたびびとなり
            舟の上に生涯を浮かべ、|ふねのうえにしょうがいをうかべ
            馬の口とらへて老いを迎ふる者は、|うまのくちとらえておいをむかうるものは
            日々旅にして旅をすみかとす。|ひびたびにしてたびをすみかとす
            """),
        passage("論語", """
            子曰はく、|しいわく
            学びて時に之を習ふ、|まなびてときにこれをならう
            亦説ばしからずや。|またよろこばしからずや
            朋有り遠方より来たる、|ともありえんぽうよりきたる
            亦楽しからずや。|またたのしからずや
            故きを温めて新しきを知る、|ふるきをあたためてあたらしきをしる
            以て師と為るべし。|もってしとなるべし
            """),
        passage("春暁", """
            春眠暁を覚えず|しゅんみんあかつきをおぼえず
            処処啼鳥を聞く|しょしょていちょうをきく
            夜来風雨の声|やらいふううのこえ
            花落つること知る多少|はなおつることしるたしょう
            """),
        passage("矛盾", """
            楚人に盾と矛とをひさぐ者有り。|そひとにたてとほことをひさぐものあり
            之を誉めて曰はく、|これをほめていわく
            吾が盾の堅きこと、能く陥すもの莫きなり、と。|わがたてのかたきこと よくとおすものなきなり と
            """),
    ]

    private static func passage(_ title: String, _ text: String) -> Passage {
        let phrases = text.split(separator: "\n").compactMap { line -> (text: String, reading: String)? in
            let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 ? (text: parts[0], reading: parts[1]) : nil
        }
        return Passage(title: title, phrases: phrases)
    }

    /// 読み上げた所を、本文の書き方に直す。直した発言には、元の文を残す。
    public static func apply(to utterances: [Utterance]) -> [Utterance] {
        let readings = passages.map { passage in passage.phrases.map { Reading.romaji(kana: $0.reading) } }
        let pieces = readings.map { trigrams($0.joined()) }
        return utterances.map { utterance -> Utterance in
            var utterance = utterance
            let heard = Reading.romaji(utterance.text)
            // 短い発言は、たまたま似ていることがある
            guard heard.count >= 14 else { return utterance }
            let mine = trigrams(heard)
            var best: (text: String, score: Double)?
            for (index, passage) in passages.enumerated() {
                // 同じ音の並びが少なければ、細かく比べない
                guard Double(mine.intersection(pieces[index]).count) >= Double(mine.count) * 0.5,
                      let found = match(heard, in: readings[index]), found.score >= 0.8, found.score > best?.score ?? 0 else { continue }
                best = (passage.phrases[found.range].map { $0.text }.joined(), found.score)
            }
            if let best, best.text != utterance.text {
                if utterance.original == nil { utterance.original = utterance.text }
                utterance.text = best.text
                utterance.full = nil
            }
            return utterance
        }
    }

    private static func trigrams(_ text: String) -> Set<String> {
        let letters = Array(text)
        guard letters.count >= 3 else { return [] }
        return Set((0...letters.count - 3).map { String(letters[$0..<$0 + 3]) })
    }

    /// heard（ローマ字）が、続いた句のどこと同じか
    static func match(_ heard: String, in phrases: [String]) -> (range: Range<Int>, score: Double)? {
        var best: (range: Range<Int>, score: Double)?
        for start in phrases.indices {
            var joined = ""
            for end in start..<phrases.count {
                joined += phrases[end]
                // 長さがかけ離れていれば比べない
                if Double(joined.count) > Double(heard.count) * 1.6 { break }
                guard Double(joined.count) >= Double(heard.count) * 0.6 else { continue }
                let score = TextDiff.similarity(heard, joined)
                if score > best?.score ?? 0 { best = (start..<end + 1, score) }
            }
        }
        return best
    }
}
