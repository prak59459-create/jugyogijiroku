import MinutesArt
import SwiftUI

/// 墨の「今日」。左に、今月の絵の掛け軸。右に、竹の竿につるした短冊の時間割。1 時間目が、いちばん右。
struct InkToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            LookScroll { large.padding(24) }
        } else {
            LookScroll {
                Group { if frame.isWide { wide } else { tall } }
                    .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 34)
            }
        }
    }

    private var season: Season { Season(sun: Heavens(month: frame.day.month, day: frame.day.day, minutes: frame.day.minutes).sunPlace) }

    private var wide: some View {
        HStack(alignment: .top, spacing: 30) {
            VStack(spacing: 16) {
                HangingScroll(day: frame.day)
                InkSeason(season: season)
                frame.badge
            }
            .frame(width: 300)
            VStack(alignment: .leading, spacing: 22) {
                frame.lessons
                frame.tools
                HStack(alignment: .top, spacing: 20) {
                    homework
                    VStack(spacing: 18) { frame.notices }
                }
            }
        }
    }

    private var tall: some View {
        TodayFlow(side: 300, spacing: 24) {
            HangingScroll(day: frame.day)
            VStack(alignment: .leading, spacing: 18) {
                InkSeason(season: season, alignment: .leading)
                frame.badge
            }
            .padding(.top, 50)
            VStack(spacing: 0) { frame.lessons }
            VStack(alignment: .leading, spacing: 12) { frame.tools }
            frame.notices
            homework
        }
    }

    private var homework: some View {
        frame.homework
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 22)
            .background { InkPaper(seed: 21) }
    }

    /// とても大きい文字の時は、上から順に並べる
    private var large: some View {
        VStack(alignment: .leading, spacing: 28) {
            LookTitle(frame.day.label, .page)
            frame.badge
            frame.notices
            frame.lessons
            frame.tools
            frame.homework
        }
    }
}

/// 二十四節気と、その頃のようす
private struct InkSeason: View {
    var season: Season
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 5) {
            Text(season.name).font(Look.shared.font(24, relativeTo: .title2)).foregroundStyle(Paper.ink)
            Text(season.phrase).font(Look.shared.font(16, relativeTo: .subheadline)).foregroundStyle(Paper.faint)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: 授業

struct InkLessons: View {
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize || table.items.count > 9 {
            VStack(spacing: 0) {
                ForEach(table.items) { item in
                    InkLine(item: item, table: table)
                    InkRule(seed: 9).fill(Paper.rule).frame(height: 2.4)
                }
            }
        } else {
            strips
        }
    }

    /// 日本の本と同じように、右から左へ並べる。読み上げの順は、1 時間目から。
    private var strips: some View {
        let count = table.items.count, gap: CGFloat = count > 6 ? 8 : 14
        return HStack(alignment: .top, spacing: gap) {
            ForEach(Array(table.items.enumerated()), id: \.element.id) { index, item in
                Tanzaku(item: item, table: table, seed: index + 3, delay: Double(index) * 0.07)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(width: item.isNow ? 148 : nil)
                    .frame(maxWidth: item.isNow ? nil : 134)
                    .accessibilityElement(children: .contain)
                    .accessibilitySortPriority(Double(count - index))
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .contain)
        .padding(.horizontal, 8)
        .padding(.top, 34)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { BambooPole().frame(height: 84) }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 短冊をつるす、竹の竿
private struct BambooPole: View {
    var body: some View {
        Canvas { context, size in
            let palette = Look.shared.palette
            let light = Color(cgColor: palette.cg("kusa")), dark = Color(cgColor: palette.cg("kusaDark")), width = size.width
            var pole = Path()
            pole.move(to: CGPoint(x: 0, y: 8))
            pole.addQuadCurve(to: CGPoint(x: width, y: 9), control: CGPoint(x: width / 2, y: 4))
            pole.addLine(to: CGPoint(x: width, y: 15))
            pole.addQuadCurve(to: CGPoint(x: 0, y: 15), control: CGPoint(x: width / 2, y: 11))
            pole.closeSubpath()
            context.fill(pole, with: .linearGradient(Gradient(colors: [light, light.opacity(0.8), dark]), startPoint: CGPoint(x: 0, y: 5), endPoint: CGPoint(x: 0, y: 15)))
            // 節
            var x: CGFloat = 64
            while x < width - 20 {
                let bend = 4 * sin(x / width * .pi)
                context.fill(Fude.line(CGPoint(x: x, y: 6 - bend), CGPoint(x: x + 1, y: 17 - bend), width: 3, BambooPole.press, bow: 1.4, seed: Int(x), gap: 4), with: .color(dark))
                x += 128
            }
        }
        .overlay(alignment: .topLeading) { ArtView("bamboo").frame(width: 112, height: 78.4).offset(x: -6, y: -3) }
        .overlay(alignment: .topTrailing) { ArtView("bamboo").frame(width: 112, height: 78.4).scaleEffect(x: -1).offset(x: 6, y: -3) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let press: [Press] = [Press(0, 0.5), Press(0.5, 1), Press(1, 0.5)]
}

/// 授業 1 つ分の短冊
private struct Tanzaku: View {
    var item: LessonItem
    var table: LessonTable
    var seed: Int
    /// 出てきた時に、ゆれ始めるまでの時間
    var delay: Double
    @State private var swings = 0

    var body: some View {
        let isNow = item.isNow
        VStack(spacing: 8) {
            number
            HStack(alignment: .top, spacing: isNow ? 7 : 3) {
                notes.padding(.top, isNow ? 54 : 44)
                name
            }
            .frame(maxHeight: .infinity, alignment: .top)
            if item.records.count > 2 { table.recordLinks(item, font: .look(.caption), lines: 1) }
            foot
        }
        .padding(.top, 32).padding(.bottom, 13).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: isNow ? 446 : 416)
        .background { back }
        .overlay(alignment: .topTrailing) { if let progress = item.progress { TanzakuProgress(ratio: progress).padding(.top, 32).padding(.bottom, 74).padding(.trailing, 7) } }
        .overlay(alignment: .top) { TanzakuCord().offset(y: -27) }
        .keyframeAnimator(initialValue: 0.0, trigger: swings) { view, angle in
            view.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: -0.06))
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.8, duration: 0.3)
                CubicKeyframe(-1.4, duration: 0.45)
                CubicKeyframe(0.8, duration: 0.45)
                CubicKeyframe(-0.35, duration: 0.45)
                CubicKeyframe(0, duration: 0.45)
            }
        }
        .task {
            guard Look.shared.moves else { return }
            try? await Task.sleep(for: .seconds(0.15 + delay))
            if !Task.isCancelled { swings += 1 }
        }
    }

    private var back: some View {
        InkPaper(seed: seed, isLifted: item.isNow)
            .overlay {
                // 授業中の短冊は、下から朱がにじむ
                if item.isNow {
                    Deckle(seed: seed).fill(LinearGradient(colors: [Paper.named("shu").opacity(0), Paper.named("shu").opacity(Look.shared.isNight ? 0.34 : 0.24)], startPoint: UnitPoint(x: 0.5, y: 0.3), endPoint: .bottom))
                }
            }
            .overlay(alignment: .top) { Circle().fill(Paper.page).overlay { Circle().stroke(.black.opacity(0.25), lineWidth: 0.8) }.frame(width: 8, height: 8).padding(.top, 11) }
            .onTapGesture { if Look.shared.moves { swings += 1 } }
    }

    private var number: some View {
        let size: CGFloat = item.isNow ? 40 : 33
        return Group {
            if let number = item.number, (1...9).contains(number) {
                ArtImage("num." + String(number))
            } else {
                InkRule(seed: 3).fill(Paper.named("usu")).frame(width: 22, height: 4)
            }
        }
        .frame(width: size, height: size)
        .opacity(isPast ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.number.map { "\($0)時間目" } ?? "時間外")
        .accessibilityAddTraits(.isStaticText)
    }

    private var isPast: Bool { item.isOver && !item.isNow }

    /// 絵と、科目の名前。名前が長い時は、字を小さくする。
    private var name: some View {
        let count = item.subject.count, big: CGFloat = item.isNow ? 40 : 31, size: CGFloat = count <= 3 ? big : count <= 5 ? big * 0.78 : big * 0.6, side: CGFloat = item.isNow ? 42 : 34
        return VStack(spacing: 7) {
            LookIcon(item.icon ?? "star").font(.system(size: side * 0.78)).frame(width: side, height: side)
            InkVertical(item.subject, size: size, limit: 9).foregroundStyle(Paper.ink)
        }
        .opacity(isPast ? 0.78 : 1)
        .overlay(alignment: .bottom) {
            if item.hasMinutes { ArtView("stampDone").frame(width: 52, height: 52).rotationEffect(.degrees(-7)).offset(x: 5, y: 62).accessibilityHidden(true) }
        }
    }

    /// 科目の左に、残りの時間と、議事録の題を縦に書く
    private var notes: some View {
        HStack(alignment: .top, spacing: 3) {
            if item.records.count <= 2 {
                ForEach(item.records.reversed()) { record in
                    Button { table.open(record.id) } label: {
                        InkVertical(record.title, size: 15.5, spacing: 0, limit: 11).padding(.horizontal, 3).padding(.vertical, 6).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Paper.pen)
                    .accessibilityLabel(record.title)
                    .padding(.vertical, -6)
                }
            }
            if let left = item.left {
                InkVertical("あと" + kanji(left) + "分", size: 17.5, spacing: 0).foregroundStyle(Paper.accent).accessibilityLabel("あと\(left)分")
            }
        }
    }

    private var foot: some View {
        VStack(spacing: 7) {
            VStack(spacing: 1) {
                if !item.time.isEmpty { Text(item.time).font(Look.shared.font(14.5, relativeTo: .caption)).foregroundStyle(Paper.ink) }
                if !item.place.isEmpty { Text(item.place).font(Look.shared.font(13.5, relativeTo: .caption)).foregroundStyle(Paper.faint) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            table.recordButton(item).controlSize(item.isNow ? .regular : .mini)
        }
    }
}

/// 短冊をつるす、赤い糸
private struct TanzakuCord: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 9, y: 42))
            path.addCurve(to: CGPoint(x: 9, y: 2), control1: CGPoint(x: 3, y: 30), control2: CGPoint(x: 3, y: 12))
            path.move(to: CGPoint(x: 9, y: 42))
            path.addCurve(to: CGPoint(x: 9, y: 2), control1: CGPoint(x: 15, y: 30), control2: CGPoint(x: 15, y: 12))
        }
        .stroke(Paper.named("shu"), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        .frame(width: 18, height: 44)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 授業の進み具合。上から下へ、朱の線をのばす。
private struct TanzakuProgress: View {
    var ratio: Double

    var body: some View {
        GeometryReader { place in
            let here = max(place.size.height * min(max(ratio, 0), 1), 8)
            InkRule(seed: 4, isVertical: true).fill(Paper.named("usu").opacity(0.5)).frame(width: 3)
                .frame(maxWidth: .infinity)
            InkRule(seed: 6, isVertical: true).fill(Paper.named("shu")).frame(width: 7, height: here).frame(maxWidth: .infinity)
        }
        .frame(width: 8)
        .accessibilityHidden(true)
    }
}

/// とても大きい文字の時の、1 行
private struct InkLine: View {
    var item: LessonItem
    var table: LessonTable

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(item.number.map { kanji($0) } ?? "–").font(Look.shared.font(26, relativeTo: .title2)).foregroundStyle(Paper.accent)
                    .accessibilityLabel(item.number.map { "\($0)時間目" } ?? "時間外")
                Text(item.subject).font(Look.shared.font(26, relativeTo: .title2)).foregroundStyle(Paper.ink)
            }
            if !item.time.isEmpty { Text(item.time).font(.look(.subheadline)) }
            if !item.place.isEmpty { Text(item.place).font(.look(.subheadline)).foregroundStyle(Paper.faint) }
            table.recordLinks(item, font: .look(.subheadline))
            table.recordButton(item)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
