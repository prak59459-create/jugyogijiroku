import MinutesArt
import SwiftUI

/// カセットの「今日」。左のデッキに、1 日分のカセット。右に、曲の一覧のような時間割。午前が A 面、午後が B 面。
struct TapeToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            LookScroll { large.padding(24) }
        } else {
            LookScroll {
                Group { if frame.isWide { wide } else { tall } }
                    .padding(.horizontal, 26).padding(.top, 20).padding(.bottom, 26)
                    .lessonPicture { DayCassette(day: frame.day, stops: $0) }
            }
        }
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(spacing: 20) {
                deck
                frame.notices
                homework
            }
            .frame(width: min((frame.size.width * 0.42).rounded(), 540))
            VStack(alignment: .leading, spacing: 18) {
                frame.lessons
                frame.tools
            }
        }
    }

    private var tall: some View {
        TodayFlow(side: (frame.size.width * 0.53).rounded()) {
            deck
            // デッキの右のいちばん上は、すぐお知らせにする
            Color.clear.frame(height: 0)
            VStack(spacing: 0) { frame.lessons }
            VStack(alignment: .leading, spacing: 12) { frame.tools }
            frame.notices
            homework
        }
    }

    /// カセットの入ったデッキ。下に、続けて録った日数のランプと、スピーカーの穴。
    private var deck: some View {
        VStack(spacing: 14) {
            LessonPlace().aspectRatio(Cassette.size, contentMode: .fit)
            HStack(spacing: 14) {
                frame.badge.fixedSize().layoutPriority(1)
                TapeGrille().frame(minWidth: 0, maxWidth: .infinity).frame(height: 30)
            }
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 22).padding(.top, 25).padding(.bottom, 20)
        .background { TapePanel() }
    }

    private var homework: some View {
        frame.homework
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
            .background { TapePaper() }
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

/// 1 日分のカセット。授業が進んだ分だけ、テープが右へ送られている。
private struct DayCassette: View {
    var day: TodayDay
    var stops: [LessonStop]

    var body: some View {
        let whole = stops.reduce(0) { $0 + max($1.end - $1.start, 0) }
        let past = stops.reduce(0) { $0 + min(max(day.minutes - $1.start, 0), max($1.end - $1.start, 0)) }
        Cassette(
            title: day.label, side: day.minutes < 720 ? "A" : "B", length: whole > 0 ? "C-\(whole)" : "",
            done: whole > 0 ? Double(past) / Double(whole) : 0, isRunning: stops.contains { $0.isNow }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: 時間割

struct TapeLessons: View {
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let morning = table.items.filter { !TapeLessons.isAfternoon($0) }, afternoon = table.items.filter { TapeLessons.isAfternoon($0) }
        VStack(spacing: 0) {
            if !morning.isEmpty { half("A", "午前", morning) }
            if !afternoon.isEmpty { half("B", "午後", afternoon) }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 10)
        .background { TapePaper() }
        .fixedSize(horizontal: false, vertical: true)
        .preference(key: LessonNoteKey.self, value: LessonNote(stops: table.stops))
    }

    private static func isAfternoon(_ item: LessonItem) -> Bool { (item.start ?? 0) >= 720 }

    private func half(_ side: String, _ name: String, _ items: [LessonItem]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(side).font(Look.shared.wide(16)).foregroundStyle(Paper.named("onLabel"))
                    .padding(.horizontal, 9).background(Paper.named("label"), in: .rect(cornerRadius: 4))
                    .accessibilityLabel(side + "面")
                Text(name).font(Look.shared.pop(16)).foregroundStyle(Paper.ink)
                TapeStripes(thick: 3)
            }
            .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 5)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                TapeLesson(item: item, table: table).overlay(alignment: .top) { if hasLine(items, index) { Paper.rule.frame(height: 1).padding(.horizontal, 12) } }
            }
        }
    }

    /// 光っている行の上と下には、線を引かない
    private func hasLine(_ items: [LessonItem], _ index: Int) -> Bool { index > 0 && !items[index].isNow && !items[index - 1].isNow }
}

private struct TapeLesson: View {
    var item: LessonItem
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.subject).font(Look.shared.pop(27, relativeTo: .title2)).foregroundStyle(Paper.ink)
                Text(when).font(.look(.subheadline)).foregroundStyle(Paper.faint)
                table.recordLinks(item, font: .look(.subheadline))
                table.recordButton(item)
            }
            .padding(.vertical, 16).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            row
                .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 8)
                .frame(minHeight: item.isNow ? 82 : 66)
                .background { if item.isNow { NowTrack(ratio: item.progress ?? 0) } }
                .padding(.vertical, item.isNow ? 3 : 0)
        }
    }

    private var ink: Color { item.isNow ? Paper.named("dark") : Paper.ink }
    private var when: String { item.place.isEmpty ? item.time : item.time + "　" + item.place }

    private var row: some View {
        HStack(spacing: 11) {
            number
            LookIcon(item.icon ?? "star", color: item.isNow ? ink : nil).font(.system(size: item.isNow ? 26 : 23)).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.subject).font(Look.shared.pop(item.isNow ? 26 : 22, relativeTo: .title2)).foregroundStyle(ink)
                Text(when).font(.look(.footnote).weight(.semibold)).foregroundStyle(item.isNow ? ink : Paper.faint)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .opacity(item.isOver && !item.isNow ? 0.85 : 1)
            .layoutPriority(1)
            leader
            if !item.records.isEmpty { table.recordLinks(item, font: .look(.subheadline).weight(.semibold), lines: 2, color: item.isNow ? ink : nil).layoutPriority(0.5) }
            if item.hasMinutes { ArtView("stampDone").frame(width: 46, height: 46).accessibilityHidden(true) }
            if item.isNow { left }
            table.recordButton(item)
        }
    }

    /// 曲の番号。科目の色の丸に、白い数字。
    private var number: some View {
        Text(item.number.map { String($0) } ?? "–").font(Look.shared.wide(17)).foregroundStyle(Paper.card)
            .frame(width: 33, height: 33).background(item.color, in: .circle)
            .opacity(item.isOver && !item.isNow ? 0.72 : 1)
            .accessibilityLabel(item.number.map { "\($0)時間目" } ?? "時間外")
    }

    /// 題と長さの間を埋める点線
    private var leader: some View {
        let color: Color = item.isNow ? ink.opacity(0.75) : Paper.named("labelRule")
        return Line().stroke(color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: [0.1, 7]))
            .frame(minWidth: 8, maxWidth: .infinity).frame(height: 3).offset(y: -3)
            .accessibilityHidden(true)
    }

    private var left: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let left = item.left { Text("あと\(left)分").font(Look.shared.pop(16, relativeTo: .headline)).foregroundStyle(ink).lineLimit(1).fixedSize() }
            ArtView("bars").frame(width: 84, height: 22).accessibilityHidden(true)
        }
        .padding(.trailing, 3)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 2, y: rect.midY))
        path.addLine(to: CGPoint(x: max(rect.maxX - 2, rect.minX + 2), y: rect.midY))
        return path
    }
}

/// 授業中の行の地。下の端で、テープが進む。
private struct NowTrack: View {
    var ratio: Double

    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(Paper.named("paperAccent"))
            .overlay { RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
            .overlay(alignment: .bottomLeading) {
                GeometryReader { place in
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.2)
                        Paper.named("stripeA").frame(width: place.size.width * min(max(ratio, 0), 1))
                    }
                }
                .frame(height: 5)
            }
            .clipShape(.rect(cornerRadius: 8))
            .shadow(color: .black.opacity(0.2), radius: 4, y: 3)
    }
}
