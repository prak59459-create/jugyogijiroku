import MinutesArt
import SwiftUI

// MARK: 地

/// 昼は、長い繊維の見える和紙。夜は、金の粉をまいた紺の紙。下に、うすい墨の遠い山。
struct InkBackdrop: View {
    var body: some View {
        let isNight = Look.shared.isNight
        Paper.page
            .overlay { Grain(name: isNight ? "sunago" : "washi", tint: isNight ? "kin" : "cha").opacity(isNight ? 0.55 : 0.5) }
            .overlay(alignment: .bottom) { ArtImage("scape.far").frame(maxWidth: .infinity, alignment: .bottom).opacity(0.5) }
            .clipped()
    }
}

extension Grain {
    /// 形を、模様で塗る時に使う
    static func paint(_ name: String, _ tint: String, scale: CGFloat = 0.5) -> ImagePaint? {
        ArtShelf.tile(name, Look.shared.palette.cg(tint)).map { ImagePaint(image: Image(decorative: $0, scale: 1 / scale)) }
    }
}

/// 手ですいた和紙 1 枚
struct InkPaper: View {
    var seed = 2
    var color: Color?
    /// 台から浮いて見せる
    var isLifted = false

    var body: some View {
        let shape = Deckle(seed: seed), isNight = Look.shared.isNight, dark: Double = isNight ? 0.42 : 0.15
        shape.fill(color ?? Paper.card)
            .shadow(color: .black.opacity(dark), radius: 1, y: 1)
            .shadow(color: .black.opacity(isLifted ? dark : dark * 0.55), radius: isLifted ? 11 : 6, y: isLifted ? 7 : 3)
            .overlay { if let grain = Grain.paint("washi", "cha") { shape.fill(grain).opacity(isNight ? 0.12 : 0.3) } }
    }
}

struct InkCard: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View { content.background { InkPaper(seed: seed) } }
}

/// お知らせ。水引をかけた手紙。
struct InkNotice: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        content.padding(.top, 26)
            .background { InkPaper(seed: seed + 20).overlay(alignment: .top) { InkCord().padding(.horizontal, 3).padding(.top, 3) } }
    }
}

/// 紅白の水引。右よりで結ぶ。
private struct InkCord: View {
    var body: some View {
        HStack(spacing: 0) {
            lines
            ArtImage("mizuhiki").frame(width: 130, height: 40)
            lines.frame(width: 26)
        }
        .frame(height: 40)
    }

    private var lines: some View {
        VStack(spacing: 0.1) {
            Paper.named("usu").opacity(0.6).frame(height: 0.5)
            Paper.named("gofun").frame(height: 2.8)
            Paper.named("shu").frame(height: 2.8)
        }
        // 結び目の絵の線と、高さをそろえる
        .offset(y: -0.4)
        .frame(maxWidth: .infinity)
    }
}

/// 上か下の帯。筆の線で区切る。
struct InkBar: View {
    var edge: VerticalEdge

    var body: some View {
        Paper.card
            .overlay { if let grain = Grain.paint("washi", "cha") { Rectangle().fill(grain).opacity(Look.shared.isNight ? 0.1 : 0.25) } }
            .overlay(alignment: edge == .bottom ? .top : .bottom) { InkRule(seed: edge == .bottom ? 7 : 3).fill(Paper.named("sumi")).frame(height: 5).padding(.horizontal, 12) }
    }
}

// MARK: 縦書き

/// 縦書きの 1 行。のばす音とかっこは回し、句読点は右上に寄せる。2 けたまでの数字は、横に並べる。
struct InkVertical: View {
    var text: String
    var size: CGFloat
    /// 字の間
    var spacing: CGFloat = 0.06
    /// これより長ければ、切って「…」を付ける
    var limit = 40

    init(_ text: String, size: CGFloat, spacing: CGFloat = 0.06, limit: Int = 40) {
        self.text = text
        self.size = size
        self.spacing = spacing
        self.limit = limit
    }

    var body: some View {
        VStack(spacing: size * spacing) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { item in InkLetter(text: item.element, size: size) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
    }

    private var pieces: [String] {
        var pieces: [String] = [], digits = ""
        func finish() {
            if digits.count > 2 { pieces += digits.map { String($0) } } else if !digits.isEmpty { pieces.append(digits) }
            digits = ""
        }
        for letter in text {
            if letter.isASCII, letter.isNumber {
                digits.append(letter)
            } else {
                finish()
                pieces.append(String(letter))
            }
        }
        finish()
        return pieces.count > limit ? Array(pieces.prefix(limit - 1)) + ["…"] : pieces
    }
}

private struct InkLetter: View {
    var text: String
    var size: CGFloat

    var body: some View {
        let place = InkLetter.place(text)
        Text(text).font(Look.shared.font(size)).fixedSize()
            .rotationEffect(.degrees(place.turn))
            .offset(x: place.x * size, y: place.y * size)
            .frame(width: size * 1.1, height: size * 1.02)
    }

    private static func place(_ text: String) -> (turn: Double, x: CGFloat, y: CGFloat) {
        switch text {
        case "ー", "〜", "～", "…", "‥", "—", "–", "-", "=", "（", "）", "(", ")", "「", "」", "『", "』", "【", "】", "〈", "〉", "《", "》", "［", "］", "[", "]": (90, 0, 0)
        case "、", "。": (0, 0.55, -0.55)
        case "ぁ", "ぃ", "ぅ", "ぇ", "ぉ", "っ", "ゃ", "ゅ", "ょ", "ァ", "ィ", "ゥ", "ェ", "ォ", "ッ", "ャ", "ュ", "ョ": (0, 0.09, -0.09)
        default: (0, 0, 0)
        }
    }
}

// MARK: 見出し

/// 見出し。ページの題は、下の筆の線が、鳥になって飛んでいく。まとまりの題は、左に朱の点を打つ。
struct InkTitle: View {
    var text: String
    var level: LookTitle.Level
    var size: CGFloat
    var style: Font.TextStyle
    @Environment(\.lookIsBare) private var isBare

    var body: some View {
        let words = Text(text).font(Look.shared.font(size * (level == .page ? 1.16 : 1.08), relativeTo: style)).foregroundStyle(Paper.ink)
        if isBare {
            words.lineLimit(1)
        } else if level == .page {
            VStack(alignment: .leading, spacing: 6) {
                words
                ArtImage("divider").frame(width: 300, height: 24)
            }
        } else if level == .section {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                InkDab().fill(Paper.named("shu")).frame(width: 8, height: 22)
                words
            }
        } else {
            words
        }
    }
}

/// 筆を置いて、下へ払った点
struct InkDab: Shape {
    func path(in rect: CGRect) -> Path {
        let from = CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY), to = CGPoint(x: rect.minX + rect.width * 0.62, y: rect.maxY)
        return Fude.line(from, to, width: Double(rect.width), InkDab.press, bow: -0.6, seed: 4, gap: 5)
    }

    private static let press: [Press] = [Press(0, 0.3), Press(0.3, 1), Press(0.65, 0.8), Press(1, 0.1)]
}

/// 項目の名前の、初めの 1 字を彫った判
struct InkNameSeal: View {
    var text: String
    var size: CGFloat
    var color = "shu"

    var body: some View {
        Text(String(text.prefix(1))).font(Look.shared.font(size * 0.68)).foregroundStyle(Paper.named("onBadge"))
            .frame(width: size, height: size)
            .background { SealShape(seed: seed).fill(Paper.named(color)) }
            .dynamicTypeSize(.large)
    }

    private var seed: Int { text.unicodeScalars.reduce(3) { ($0 &* 31 &+ Int($1.value)) % 997 } }
}

/// 議事録の見出し。左の罫線の上に判を押し、右へ、かすれた線がのびる。
struct InkHeading: View {
    var text: String
    var isOnLine: Bool

    var body: some View {
        HStack(spacing: 12) {
            if !isOnLine { InkNameSeal(text: text, size: 28) }
            Text(text).font(Look.shared.font(23, relativeTo: .title3)).foregroundStyle(Paper.ink)
            DryTail(seed: text.count + 4, hairs: 5).fill(Paper.named("usu").opacity(0.75)).frame(minWidth: 40, maxWidth: 210).frame(height: 9)
        }
        .overlay(alignment: .leading) { if isOnLine { InkNameSeal(text: text, size: 31).offset(x: InkHeading.gap - 15.5) } }
    }

    /// 見出しの左の端から、余白の線のまん中まで（NotebookView の並べ方に合わせる）
    private static let gap: CGFloat = -15
}

/// 議事録の左の余白に引く、朱の 2 本の罫線
struct InkMarginLine: View {
    var body: some View {
        HStack(spacing: 2.4) {
            Paper.margin.frame(width: 1.4)
            Paper.margin.opacity(0.6).frame(width: 0.8)
        }
        .frame(width: 2)
    }
}

/// 一覧の見出し
struct InkCaption: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            SealShape(seed: 6, chips: 3).fill(Paper.named("shu")).frame(width: 10, height: 10)
            Text(text).font(Look.shared.font(17, relativeTo: .subheadline)).foregroundStyle(Paper.faint).layoutPriority(1)
            InkRule(seed: text.count + 2).fill(Paper.named("usu").opacity(0.5)).frame(height: 3).frame(maxWidth: 170)
        }
        .padding(.bottom, 4)
    }
}

/// 一覧の 1 行。選んだ行には、うすい墨を引く。
struct InkRow: View {
    var isSelected: Bool

    var body: some View {
        if isSelected {
            InkSwath(seed: 5, tail: 0.3).fill(Paper.named("usu").opacity(0.24)).padding(.horizontal, 4).padding(.vertical, 1)
                .overlay(alignment: .leading) { InkDab().fill(Paper.named("shu")).frame(width: 7).frame(maxHeight: 40).padding(.leading, 7) }
        } else {
            InkRule(seed: 9).fill(Paper.rule).frame(height: 2.4).padding(.horizontal, 14)
        }
    }
}

// MARK: 印

/// 終わったかの印。まだなら筆の丸、終わると花丸を付ける。
struct InkCheck: View {
    var isOn: Bool
    /// 見ている間に付けた時だけ、書く所を見せる
    @State private var isFresh = false

    var body: some View {
        Group {
            if !isOn {
                ArtImage("check.off")
            } else if isFresh {
                ArtView("check.on")
            } else {
                ArtImage("check.on")
            }
        }
        .frame(width: 34, height: 34)
        .padding(-3)
        .onChange(of: isOn) { isFresh = true }
    }
}

/// 続けて録った日数。1 日に 1 つ、判を押す。
struct InkStreak: View {
    var days: Int

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { index in
                    let blot = InkBlot(seed: index + 3, rag: 0.09)
                    if index < days { blot.fill(Paper.named("shu")).frame(width: 13, height: 13) } else { blot.stroke(Paper.named("usu"), lineWidth: 1.4).frame(width: 11, height: 11).padding(1) }
                }
            }
            Text(number + "日続けて録音").font(Look.shared.font(17)).foregroundStyle(Paper.faint)
        }
        .lineLimit(1)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(days) + "日続けて録音")
        .accessibilityAddTraits(.isStaticText)
    }

    private var number: String { days < 100 ? kanji(days) : String(days) }
}

/// 進み具合。筆が、線を引いていく。
struct InkProgress: View {
    var ratio: Double

    var body: some View {
        GeometryReader { place in
            let right = place.size.width - 12, here = max(right * min(max(ratio, 0), 1), 6), y = place.size.height - 7
            InkRule(seed: 6).fill(Paper.named("usu").opacity(0.4)).frame(width: right, height: 4).position(x: right / 2, y: y)
            InkRule(seed: 8).fill(Paper.named("sumi")).frame(width: right, height: 9)
                .mask(alignment: .leading) { Rectangle().frame(width: here) }
                .position(x: right / 2, y: y)
            // 筆の先が、絵の左から 9、上から 57 の所にある
            ArtView("brush.small").frame(width: 34, height: 44.3).position(x: here + 10.4, y: y - 20)
        }
        .frame(height: 50)
    }
}
