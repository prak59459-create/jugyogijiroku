import SwiftUI

extension Look {
    /// 丸くて太い字体。題より小さい字は、いつもこれになる。題くらい大きい字にも使う時は、これを呼ぶ。
    func pop(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = fontCount
        guard Look.has("MochiyPopOne-Regular") else { return font(size, relativeTo: style) }
        return Font.custom("MochiyPopOne-Regular", size: size, relativeTo: style)
    }

    /// 横に広い字体。小さくしても読める、英字と数字に使う。
    func wide(_ size: CGFloat) -> Font {
        _ = fontCount
        guard Look.has("DelaGothicOne-Regular") else { return font(size) }
        return Font.custom("DelaGothicOne-Regular", size: size, relativeTo: .body)
    }
}

// MARK: しま模様

/// 帯のしま。上から、赤、だいだい、黄。どの絵の中も、この 3 本が通っている。
struct TapeStripes: View {
    /// 1 本の太さ
    var thick: CGFloat = 4

    var body: some View {
        VStack(spacing: 0) {
            Paper.named("stripeA").frame(height: thick)
            Paper.named("stripeB").frame(height: thick)
            Paper.named("stripeC").frame(height: thick)
        }
    }
}

/// 右の端で、ななめ下へ折れるしま。ページの題の下に引く。
struct TapeSwoosh: View {
    private let thick: CGFloat = 5

    var body: some View {
        ZStack {
            ForEach(Array(["stripeA", "stripeB", "stripeC"].enumerated()), id: \.element) { index, name in
                SwooshLine(far: thick * (CGFloat(index) + 0.5)).stroke(Paper.named(name), style: StrokeStyle(lineWidth: thick + 0.3, lineCap: .butt, lineJoin: .miter))
            }
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}

/// far は、いちばん上の縁からの距離。折れた後も、同じ距離を保つ。
private struct SwooshLine: Shape {
    var far: CGFloat

    func path(in rect: CGRect) -> Path {
        let fall: CGFloat = 15, turn = rect.maxX - fall
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + far))
        path.addLine(to: CGPoint(x: turn - far * 0.4142, y: rect.minY + far))
        path.addLine(to: CGPoint(x: turn + fall - far * 0.7071, y: rect.minY + fall + far * 0.7071))
        return path
    }
}

/// まとまりの題の左に付ける、ななめの 3 本
struct TapeSlashes: View {
    var body: some View {
        HStack(spacing: 0) {
            Slash().fill(Paper.named("stripeA")).frame(width: 12)
            Slash().fill(Paper.named("stripeB")).frame(width: 12).padding(.leading, -6)
            Slash().fill(Paper.named("stripeC")).frame(width: 12).padding(.leading, -6)
        }
        .frame(height: 21)
        .accessibilityHidden(true)
    }
}

private struct Slash: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: 地

/// ざらっとしたプラスチックの地に、右の下から、太いしまが曲がってのびる
struct TapeBackdrop: View {
    var body: some View {
        // 大きな絵は、地の大きさを変えないように、上に重ねる
        Paper.page
            .overlay { Grain(name: "paper", tint: "plasticEdge", scale: 1).opacity(Look.shared.isNight ? 0.2 : 0.4) }
            .overlay(alignment: .bottomTrailing) { ArtImage("room").frame(width: 900, height: 640) }
            .clipped()
    }
}

/// デッキの、黒いパネル。四すみを、ねじで留める。
struct TapePanel: View {
    var radius: CGFloat = 14
    var hasScrews = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius), light: Color = Paper.named("deckLight"), base: Color = Paper.named("deck"), dark: Color = Paper.named("deckDark")
        let face = LinearGradient(stops: [.init(color: light, location: 0), .init(color: base, location: 0.12), .init(color: base, location: 0.86), .init(color: dark, location: 1)], startPoint: .top, endPoint: .bottom)
        shape.fill(face)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
            .overlay { if hasScrews { screws.padding(9) } }
            .shadow(color: .black.opacity(0.32), radius: 9, y: 6)
    }

    private var screws: some View {
        VStack {
            HStack {
                screw(0)
                Spacer()
                screw(40)
            }
            Spacer()
            HStack {
                screw(75)
                Spacer()
                screw(20)
            }
        }
    }

    private func screw(_ turn: Double) -> some View { ArtImage("screw").frame(width: 13, height: 13).rotationEffect(.degrees(turn)) }
}

/// スピーカーの穴
struct TapeGrille: View {
    var body: some View {
        let hole: Color = Paper.named("deckDark"), edge: Color = Paper.named("deckLight")
        Canvas { context, size in
            let step: CGFloat = 9, columns = max(Int(size.width / step), 1), rows = max(Int(size.height / step), 1)
            var holes = Path(), edges = Path()
            for row in 0..<rows {
                for column in 0..<(row % 2 == 0 ? columns : columns - 1) {
                    let x = (CGFloat(column) + (row % 2 == 0 ? 0.5 : 1)) * step, y = (CGFloat(row) + 0.5) * step
                    holes.addEllipse(in: CGRect(x: x - 2.4, y: y - 2.4, width: 4.8, height: 4.8))
                    edges.addEllipse(in: CGRect(x: x - 2.4, y: y - 1.6, width: 4.8, height: 4.8))
                }
            }
            context.fill(edges, with: .color(edge))
            context.fill(holes, with: .color(hole))
        }
        .accessibilityHidden(true)
    }
}

// MARK: 囲み

struct TapeCard: ViewModifier {
    func body(content: Content) -> some View { content.background { TapePaper() } }
}

/// カセットのケースに入れる、厚い紙。hasStripes なら、上の端にしまを刷る。
struct TapePaper: View {
    var hasStripes = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        shape.fill(Paper.card)
            .overlay(alignment: .top) { if hasStripes { TapeStripes(thick: 4) } }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Paper.named("plasticEdge").opacity(Look.shared.isNight ? 0.5 : 0.35), lineWidth: 1) }
            .shadow(color: .black.opacity(0.15), radius: 5, y: 3)
    }
}

struct TapeNotice: ViewModifier {
    func body(content: Content) -> some View { content.padding(.top, 8).background { TapePaper(hasStripes: true) } }
}

/// 上か下の、プラスチックの帯
struct TapeBar: View {
    var edge: VerticalEdge

    var body: some View {
        let isTop = edge == .top
        LinearGradient(colors: [Paper.named("plasticLight"), Paper.named("plastic")], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: isTop ? .bottom : .top) { Paper.named("plasticEdge").frame(height: 1) }
            .shadow(color: .black.opacity(0.16), radius: 5, y: isTop ? 2 : -2)
    }
}

// MARK: 文字を打ち出したラベル

/// プラスチックのテープに、文字を 1 つずつ打ち出したラベル
struct Dymo: View {
    var text: String
    var size: CGFloat = 12.5
    /// 色の名前
    var color = "label"
    var style: Font.TextStyle = .caption

    var body: some View {
        let ink: Color = color == "label" ? Paper.named("onLabel") : Paper.over(color)
        Text(text).font(Look.shared.pop(size, relativeTo: style)).kerning(size * 0.08).foregroundStyle(ink)
            .padding(.leading, size * 0.8).padding(.trailing, size * 0.7).padding(.vertical, size * 0.24)
            .background { DymoBack(color: Paper.named(color)) }
    }
}

struct DymoBack: View {
    var color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2.5).fill(color)
            .overlay(alignment: .top) { Color.white.opacity(0.26).frame(height: 1).padding(.top, 1) }
            .overlay(alignment: .bottom) { Color.black.opacity(0.26).frame(height: 2) }
            .clipShape(.rect(cornerRadius: 2.5))
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
    }
}

// MARK: 見出し

/// 見出し。ページの題は、下にしまを引く。まとまりの題は、左にななめの 3 本。
struct TapeTitle: View {
    var text: String
    var level: LookTitle.Level
    var size: CGFloat
    var style: Font.TextStyle
    @Environment(\.lookIsBare) private var isBare

    var body: some View {
        // 太い字体は、小さいと中がつぶれるので、大きい題だけに使う
        let face: Font = level == .page ? Look.shared.font(size, relativeTo: style) : Look.shared.pop(size * 0.96, relativeTo: style)
        let words = Text(text).font(face).foregroundStyle(Paper.ink)
        if isBare {
            words.lineLimit(1)
        } else if level == .page {
            VStack(alignment: .leading, spacing: 5) {
                words
                TapeSwoosh().frame(width: 290)
            }
        } else if level == .section {
            HStack(spacing: 11) {
                TapeSlashes()
                words
            }
        } else {
            words
        }
    }
}

/// 議事録の見出し。打ち出したラベルと、音の波。左の余白のテープには、同じ色のつぎ目を貼る。
struct TapeHeading: View {
    var text: String
    var isOnLine: Bool

    var body: some View {
        let color = HeadingColor.name(text)
        HStack(spacing: 14) {
            Dymo(text: text, size: 18.5, color: color, style: .title3)
            TapeWave(seed: text.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 9973 }).frame(minWidth: 40, maxWidth: 260).frame(height: 24)
        }
        .overlay(alignment: .leading) { if isOnLine { splice(Paper.named(color)).offset(x: TapeHeading.gap - 12) } }
    }

    private func splice(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(color)
            .overlay { RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.white.opacity(0.35), lineWidth: 1) }
            .frame(width: 24, height: 13)
            .rotationEffect(.degrees(-9))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
    }

    /// 見出しの左の端から、余白のテープのまん中まで（NotebookView の並べ方に合わせる）
    private static let gap: CGFloat = -12
}

/// 見出しの右にのびる、音の波。形は、見出しの字で決まる。
struct TapeWave: View {
    var seed: Int

    var body: some View {
        let colors: [Color] = [Paper.named("stripeA"), Paper.named("stripeB"), Paper.named("stripeC")]
        Canvas { context, size in
            var dice = Dice(seed), x: CGFloat = 1.5
            while x < size.width - 2 {
                let far = x / size.width, swell = 0.5 + 0.5 * abs(sin(Double(x) * 0.055 + Double(seed)))
                let tall = max(size.height * (1 - far) * CGFloat(swell * (0.3 + 0.7 * Double(dice.roll()))), 2.4)
                let bar = CGRect(x: x - 1.3, y: (size.height - tall) / 2, width: 2.6, height: tall)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.3), with: .color(colors[min(Int(far * 3), 2)].opacity(1 - Double(far) * 0.5)))
                x += 4.6
            }
        }
        .accessibilityHidden(true)
    }
}

/// 議事録の左の余白を通る、テープ
struct TapeMarginLine: View {
    var body: some View {
        let dark: Color = Paper.named("tapeB"), light: Color = Paper.named("tapeA")
        LinearGradient(stops: [.init(color: light, location: 0), .init(color: dark, location: 0.25), .init(color: dark, location: 0.7), .init(color: light, location: 1)], startPoint: .leading, endPoint: .trailing)
            .frame(width: 8)
    }
}

/// 終わったかの印。カセットのつめを折ると、もう消えないように、終わった宿題はつめが折れる。
struct TapeCheck: View {
    var isOn: Bool

    var body: some View {
        ZStack {
            ArtImage("tab.hole")
            CheckMark().trim(from: 0, to: isOn ? 1 : 0)
                .stroke(Paper.named("lampOn"), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .padding(.horizontal, 7).padding(.top, 8.5).padding(.bottom, 7.5)
                .shadow(color: Paper.named("stripeB").opacity(isOn ? 0.9 : 0), radius: 3)
                .animation(Look.shared.moves ? .easeOut(duration: 0.22).delay(isOn ? 0.16 : 0) : nil, value: isOn)
            ArtImage("tab.piece")
                .rotationEffect(.degrees(isOn ? 78 : 0), anchor: .topTrailing).offset(x: isOn ? 9 : 0, y: isOn ? 24 : 0).opacity(isOn ? 0 : 1)
                .animation(Look.shared.moves ? .easeIn(duration: 0.3) : nil, value: isOn)
        }
        .frame(width: 28, height: 28)
    }
}
