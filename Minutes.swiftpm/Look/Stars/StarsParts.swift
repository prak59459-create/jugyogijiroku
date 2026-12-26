import MinutesArt
import SwiftUI

// MARK: 形

/// とがった星。pinch が小さいほど、細くとがる。
struct Glint: Shape {
    var pinch: CGFloat = 0.14

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height) / 2
        return Glint.path(CGPoint(x: rect.midX, y: rect.midY), size, pinch)
    }

    static func path(_ center: CGPoint, _ size: CGFloat, _ pinch: CGFloat = 0.14) -> Path {
        let near = size * pinch
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - size))
        path.addQuadCurve(to: CGPoint(x: center.x + size, y: center.y), control: CGPoint(x: center.x + near, y: center.y - near))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + size), control: CGPoint(x: center.x + near, y: center.y + near))
        path.addQuadCurve(to: CGPoint(x: center.x - size, y: center.y), control: CGPoint(x: center.x - near, y: center.y + near))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y - size), control: CGPoint(x: center.x - near, y: center.y - near))
        path.closeSubpath()
        return path
    }
}

/// 角を丸くえぐった四角。昔の地図の、題の囲み。
struct Notched: InsettableShape {
    var notch: CGFloat = 12
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset), cut = max(min(notch, box.width / 2, box.height / 2), 0)
        let left = box.minX, right = box.maxX, top = box.minY, bottom = box.maxY
        var path = Path()
        path.move(to: CGPoint(x: left + cut, y: top))
        path.addLine(to: CGPoint(x: right - cut, y: top))
        path.addQuadCurve(to: CGPoint(x: right, y: top + cut), control: CGPoint(x: right - cut, y: top + cut))
        path.addLine(to: CGPoint(x: right, y: bottom - cut))
        path.addQuadCurve(to: CGPoint(x: right - cut, y: bottom), control: CGPoint(x: right - cut, y: bottom - cut))
        path.addLine(to: CGPoint(x: left + cut, y: bottom))
        path.addQuadCurve(to: CGPoint(x: left, y: bottom - cut), control: CGPoint(x: left + cut, y: bottom - cut))
        path.addLine(to: CGPoint(x: left, y: top + cut))
        path.addQuadCurve(to: CGPoint(x: left + cut, y: top), control: CGPoint(x: left + cut, y: top + cut))
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> Notched { Notched(notch: notch, inset: inset + amount) }
}

/// 2 本の線で囲み、四すみに星を置いた札
struct StarsPlate: View {
    var notch: CGFloat = 12
    var color: Color?
    /// 四すみの星
    var hasStars = true

    var body: some View {
        let line: Color = Paper.margin
        Notched(notch: notch).fill(color ?? Paper.card)
            .overlay { Notched(notch: notch).stroke(line, lineWidth: 1.6) }
            .overlay { Notched(notch: notch, inset: 4).stroke(line.opacity(0.8), lineWidth: 0.7) }
            .overlay { if hasStars { StarsCorners(notch: notch).fill(line) } }
    }
}

/// 四すみの星。角のえぐれた所に置く。
private struct StarsCorners: Shape {
    var notch: CGFloat

    func path(in rect: CGRect) -> Path {
        let near = notch * 0.22, size = notch * 0.42
        var path = Path()
        for x in [rect.minX + near, rect.maxX - near] {
            for y in [rect.minY + near, rect.maxY - near] { path.addPath(Glint.path(CGPoint(x: x, y: y), size, 0.2)) }
        }
        return path
    }
}

// MARK: ラテン語

/// 昔の星図の、ラテン語の添え書き。読み上げない。
enum Latin {
    static func of(_ text: String) -> String? {
        let words: [(key: String, latin: String)] = [
            ("国語", "LITTERAE"), ("現代文", "LITTERAE"), ("古", "ANTIQVA"), ("漢", "SINICA"), ("理科", "SCIENTIA"), ("物理", "PHYSICA"), ("化学", "CHEMIA"),
            ("生物", "BIOLOGIA"), ("地学", "GEOLOGIA"), ("数学", "MATHEMATICA"), ("算数", "ARITHMETICA"), ("英", "LINGVA ANGLICA"), ("社会", "CIVITAS"), ("地理", "GEOGRAPHIA"),
            ("歴史", "HISTORIA"), ("日本史", "HISTORIA"), ("世界史", "HISTORIA"), ("公", "CIVITAS"), ("情報", "INFORMATICA"), ("技術", "TECHNICA"), ("家庭", "OECONOMIA"),
            ("音楽", "MVSICA"), ("美術", "ARS PICTORIA"), ("体育", "GYMNASTICA"), ("保健", "MEDICINA"), ("道徳", "ETHICA"), ("宿題", "PENSA"), ("議事録", "ACTA"),
            ("勉強", "STVDIA"), ("設定", "INSTRVMENTA"), ("今日", "HODIE"), ("覚", "MEMORIA"), ("カード", "MEMORIA"), ("テスト", "EXAMEN"), ("専門", "ARS"),
        ]
        return words.first { text.contains($0.key) }?.latin
    }

    /// 曜日。ラテン語では、曜日は太陽と月と惑星の名前。
    static func weekday(_ name: String) -> String {
        let names: [String: String] = [
            "日": "DIES SOLIS", "月": "DIES LVNAE", "火": "DIES MARTIS", "水": "DIES MERCVRII", "木": "DIES IOVIS", "金": "DIES VENERIS", "土": "DIES SATVRNI",
        ]
        return names[name] ?? ""
    }

    /// 1 から 39 までの、ローマ数字
    static func roman(_ number: Int?) -> String {
        guard let number, (1...39).contains(number) else { return "–" }
        let ones = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX"]
        return String(repeating: "X", count: number / 10) + ones[number % 10]
    }
}

struct LatinText: View {
    var text: String
    var size: CGFloat = 10.5

    init(_ text: String, size: CGFloat = 10.5) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text).font(Look.shared.font(size, relativeTo: .caption2)).kerning(size * 0.19).foregroundStyle(Paper.faint).lineLimit(1)
            .accessibilityHidden(true)
    }
}

// MARK: 地

/// 夜は星空、昼は、円の目盛りをうすく引いた古い紙
struct StarsBackdrop: View {
    var body: some View {
        if Look.shared.isNight { night } else { day }
    }

    private var night: some View {
        ZStack {
            Paper.page
            RadialGradient(colors: [Paper.named("skyDeep"), Paper.named("skyDeep").opacity(0)], center: UnitPoint(x: 0.7, y: 0), startRadius: 0, endRadius: 820)
            Canvas { context, size in
                var dice = Dice(9)
                let light = Color(cgColor: Look.shared.palette.cg("star"))
                for index in 0..<Int(min(size.width * size.height / 5600, 300)) {
                    let x = dice.roll() * size.width, y = dice.roll() * size.height, wide = 0.8 + dice.roll() * 1.7, clear = 0.15 + dice.roll() * 0.5
                    if index % 23 == 0 {
                        context.fill(Glint.path(CGPoint(x: x, y: y), 4.5 + wide, 0.1), with: .color(light.opacity(clear)))
                    } else {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: wide, height: wide)), with: .color(light.opacity(clear)))
                    }
                }
            }
        }
    }

    private var day: some View {
        ZStack {
            Paper.page
            Grain(name: "paper", tint: "margin", scale: 1).opacity(0.5)
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.98, y: size.height * 1.02), line = Color(cgColor: Look.shared.palette.cg("rule"))
                let radii: [CGFloat] = [180, 300, 420, 560, 720, 900]
                for radius in radii {
                    context.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(line.opacity(0.5)), lineWidth: 0.9)
                }
                var rays = Path()
                for index in 0..<24 {
                    let angle = Double(index) * .pi / 12, x = cos(angle), y = sin(angle)
                    rays.move(to: CGPoint(x: center.x + 180 * x, y: center.y + 180 * y))
                    rays.addLine(to: CGPoint(x: center.x + 900 * x, y: center.y + 900 * y))
                }
                context.stroke(rays, with: .color(line.opacity(0.4)), lineWidth: 0.7)
            }
        }
    }
}

// MARK: 囲み

struct StarsCard: ViewModifier {
    func body(content: Content) -> some View { content.background { StarsPlate() } }
}

/// お知らせ。内側の線を、点線にする。
struct StarsNotice: ViewModifier {
    func body(content: Content) -> some View {
        content.background {
            Notched(notch: 12).fill(Paper.card)
                .overlay { Notched(notch: 12).stroke(Paper.margin, lineWidth: 1.4) }
                .overlay { Notched(notch: 12, inset: 4.5).stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [0.1, 4.2])) }
        }
    }
}

/// 上か下の帯。まん中に星を置いた線で区切る。
struct StarsBar: View {
    var edge: VerticalEdge

    var body: some View {
        Paper.card.overlay(alignment: edge == .bottom ? .top : .bottom) {
            HStack(spacing: 9) {
                line
                Glint(pinch: 0.18).fill(Paper.named("spot")).frame(width: 13, height: 13)
                line
            }
            .frame(height: 1.4)
        }
    }

    private var line: some View { Paper.margin.frame(height: 1.4) }
}

// MARK: 見出し

/// 見出し。ページの題は、下に太陽の付いた線を引く。まとまりの題は、左に星、右にラテン語。
struct StarsTitle: View {
    var text: String
    var level: LookTitle.Level
    var size: CGFloat
    var style: Font.TextStyle
    /// 録音の画面の上。題のすぐ下に、ラテン語を書く。
    @Environment(\.lookIsBare) private var isBare

    var body: some View {
        let words = Text(text).font(Look.shared.font(size, relativeTo: style)).foregroundStyle(Paper.ink)
        if isBare {
            VStack(alignment: .leading, spacing: 3) {
                words.lineLimit(1)
                if let latin = Latin.of(text) { LatinText(latin, size: 9.5).fixedSize() }
            }
        } else if level == .page {
            VStack(alignment: .leading, spacing: 5) {
                words
                ArtImage("divider").frame(width: 300, height: 22)
            }
        } else if level == .section {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Glint(pinch: 0.18).fill(Paper.named("spot")).frame(width: 17, height: 17)
                words
                if let latin = Latin.of(text) { LatinText(latin).fixedSize() }
            }
        } else {
            words
        }
    }
}

/// 議事録の見出し。左の点線の上に、色の付いた大きな星。右へ、星をつないだ線がのびる。
struct StarsHeading: View {
    var text: String
    var isOnLine: Bool

    var body: some View {
        let color: Color = Paper.named(HeadingColor.name(text))
        HStack(spacing: 14) {
            if !isOnLine { star(color).frame(width: 26, height: 26) }
            Text(text).font(Look.shared.font(21, relativeTo: .title3)).foregroundStyle(Paper.ink)
            StarsThread(seed: text.unicodeScalars.reduce(3) { ($0 &* 31 &+ Int($1.value)) % 9973 }).frame(minWidth: 40, maxWidth: 230).frame(height: 26)
        }
        .overlay(alignment: .leading) { if isOnLine { star(color).frame(width: 30, height: 30).offset(x: StarsHeading.gap - 15) } }
    }

    private func star(_ color: Color) -> some View {
        ZStack {
            Circle().fill(Paper.page).padding(3)
            Glint(pinch: 0.13).fill(color)
            Circle().fill(Paper.card).frame(width: 5, height: 5)
        }
    }

    /// 見出しの左の端から、余白の線のまん中まで（NotebookView の並べ方に合わせる）
    private static let gap: CGFloat = -15
}

/// 見出しの右にのびる、小さな星のつながり。形は、見出しの字で決まる。
struct StarsThread: View {
    var seed: Int

    var body: some View {
        Canvas { context, size in
            var dice = Dice(seed), points: [CGPoint] = [], x: CGFloat = 5
            while x < size.width - 6 {
                points.append(CGPoint(x: x, y: size.height * (0.22 + 0.56 * dice.roll())))
                x += 26 + dice.roll() * 30
            }
            let line = Color(cgColor: Look.shared.palette.cg("margin")), light = Color(cgColor: Look.shared.palette.cg("spot"))
            context.stroke(StarsThread.chain(points, gap: 6), with: .color(line.opacity(0.8)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            for (index, point) in points.enumerated() {
                let isBig = index == points.count - 1
                if isBig { context.fill(Glint.path(point, 6.5, 0.18), with: .color(light)) } else { context.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)), with: .color(line)) }
            }
        }
        .accessibilityHidden(true)
    }

    /// 星の手前で切った線
    static func chain(_ points: [CGPoint], gap: CGFloat) -> Path {
        var path = Path()
        for index in 1..<max(points.count, 1) {
            let from = points[index - 1], to = points[index], length = max(hypot(to.x - from.x, to.y - from.y), 1)
            guard length > gap * 2 else { continue }
            let ux = (to.x - from.x) / length, uy = (to.y - from.y) / length
            path.move(to: CGPoint(x: from.x + ux * gap, y: from.y + uy * gap))
            path.addLine(to: CGPoint(x: to.x - ux * gap, y: to.y - uy * gap))
        }
        return path
    }
}

/// 議事録の左の余白に引く、点線
struct StarsMarginLine: View {
    var body: some View {
        GeometryReader { place in
            Path { path in
                path.move(to: CGPoint(x: 1, y: 2))
                path.addLine(to: CGPoint(x: 1, y: max(place.size.height - 2, 2)))
            }
            .stroke(Paper.margin, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 6]))
        }
        .frame(width: 2)
    }
}

/// 終わったかの印。まだなら点線の丸、終わると星がともる。
struct StarsCheck: View {
    var isOn: Bool
    var scale: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.6 * scale, lineCap: .round, dash: [0.1, 4.1 * scale])).padding(3 * scale)
            Circle().fill(Paper.named("spot").opacity(0.24)).scaleEffect(isOn ? 1 : 0.2).opacity(isOn ? 1 : 0)
            Glint(pinch: 0.2).fill(Paper.named("spot")).scaleEffect(isOn ? 1 : 0.1).rotationEffect(.degrees(isOn ? 0 : -90)).opacity(isOn ? 1 : 0)
        }
        .frame(width: 28 * scale, height: 28 * scale)
        .animation(Look.shared.moves ? .spring(duration: 0.45, bounce: 0.45) : nil, value: isOn)
    }
}
