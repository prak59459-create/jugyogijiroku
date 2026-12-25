import MinutesArt
import SwiftUI

/// 黒板の「今日」。右の端に日付を縦に書き、下にチョークを置く。
struct BoardToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                LookScroll {
                    if frame.isWide { wide } else { tall }
                }
                if !typeSize.isAccessibilitySize { BoardDate(day: frame.day).padding(.trailing, 18) }
            }
            BoardTray(left: BoardToday.chalkLeft(frame.day))
        }
    }

    /// 白いチョークは、朝の 8 時から夕方の 4 時までに短くなる
    private static func chalkLeft(_ day: TodayDay) -> Double { min(max(1 - Double(day.minutes - 480) / 480, 0.12), 1) }

    private var wide: some View {
        HStack(alignment: .top, spacing: 30) {
            VStack(alignment: .leading, spacing: 16) {
                lessonPart
                frame.tools
            }
            VStack(alignment: .leading, spacing: 22) {
                frame.notices
                frame.homework
                BoardDoodle(day: frame.day).frame(maxWidth: 150).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: 330)
        }
        .padding(.leading, 32).padding(.trailing, 22).padding(.top, 14).padding(.bottom, 24)
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 24) {
            lessonPart
            frame.notices
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 24) {
                    frame.homework
                    frame.tools
                }
                Spacer(minLength: 0)
                BoardDoodle(day: frame.day).frame(width: 180)
            }
        }
        .padding(.leading, 28).padding(.trailing, 20).padding(.top, 14).padding(.bottom, 24)
    }

    private var lessonPart: some View {
        VStack(alignment: .leading, spacing: 14) {
            if typeSize.isAccessibilitySize { LookTitle(frame.day.label, .page) }
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                LookTitle("今日の授業", .page)
                Spacer(minLength: 0)
                frame.badge
            }
            frame.lessons
        }
    }
}

/// 右の端の日付。黒板と同じように、漢字で縦に書く。
struct BoardDate: View {
    var day: TodayDay

    var body: some View {
        let rest: String = day.left > 0 ? "のこり" + kanji(day.left) + "時間" : day.isOver ? "おつかれさま" : "おやすみ"
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 20) {
                VerticalText(text: day.weekday + "曜日", size: 22)
                VerticalText(text: rest, size: 22)
            }
            .foregroundStyle(Paper.faint)
            VerticalText(text: kanji(day.month) + "月" + kanji(day.day) + "日", size: 33, spacing: 3).foregroundStyle(Paper.ink)
        }
        .chalked()
        .padding(.leading, 20).padding(.top, 20)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) { duty }
        .background(alignment: .leading) {
            Chalk { rect in [ChalkStroke(path: Rough.line(CGPoint(x: rect.midX, y: rect.minY + 10), CGPoint(x: rect.midX, y: rect.maxY - 4), 17), color: Paper.faint, width: 2.4)] }
                .frame(width: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
    }

    /// 日付の下の、日直。狭い時は書かない。
    private var duty: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 14) {
                Color.clear.frame(width: 1, height: 440)
                VerticalText(text: "日直　ねこ", size: 20)
            }
            Color.clear.frame(width: 1, height: 1)
        }
        .foregroundStyle(Paper.faint).chalked()
        .padding(.bottom, 14).padding(.trailing, 4)
    }
}

/// 時間帯で変わる、らくがき。さわると、黒板消しで拭いて、別の絵を描く。
struct BoardDoodle: View {
    var day: TodayDay
    @State private var count = 0
    /// 拭いた所まで（0 から 1）
    @State private var wiped = 0.0
    @State private var isWiping = false

    var body: some View {
        let names = [now, season, "heno", "whale", "ufo"]
        ArtView(names[count % names.count], turn: count)
            .mask { Color.black.scaleEffect(x: 1 - wiped, anchor: .trailing) }
            .overlay { if isWiping { eraser } }
            .contentShape(.rect)
            .onTapGesture { change() }
            .accessibilityHidden(true)
    }

    private var eraser: some View {
        GeometryReader { place in
            let size = place.size
            ArtImage("eraser").frame(width: size.height * 0.95).rotationEffect(.degrees(90))
                .position(x: size.width * wiped, y: size.height * (0.5 + 0.08 * sin(wiped * 9)))
        }
    }

    private func change() {
        guard !isWiping else { return }
        guard Look.shared.moves else { return count += 1 }
        isWiping = true
        withAnimation(.easeInOut(duration: 0.55)) { wiped = 1 } completion: {
            count += 1
            wiped = 0
            isWiping = false
        }
    }

    private var now: String {
        if day.left == 0 { return day.isOver ? "plane" : "catSleep" }
        return day.minutes < 10 * 60 ? "sun" : (12 * 60..<13 * 60 + 30).contains(day.minutes) ? "riceball" : "cat"
    }

    private var season: String {
        switch day.month {
        case 3...5: "sakura"
        case 6...8: "chime"
        case 9...11: "moon"
        default: "snowman"
        }
    }
}

/// 時間割の表。今の授業は、黄色のチョークで囲む。
struct BoardLessons: View {
    var table: LessonTable

    var body: some View {
        let items = table.items, now = items.firstIndex { $0.isNow }
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                BoardLesson(item: item, table: table)
                    .overlay(alignment: .top) {
                        // 今の授業の上と下は、黄色の丸と重なるので引かない
                        if index != now, index - 1 != now || index == 0 { BoardRule(isThick: index == 0, seed: 300 + index) }
                    }
            }
        }
        .overlay(alignment: .bottom) { if !items.isEmpty, now != items.count - 1 { BoardRule(isThick: true, seed: 399) } }
        // 右の列が長くても、行の高さは変えない
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 横の線
struct BoardRule: View {
    var isThick = false
    var seed: Int

    var body: some View {
        Chalk { rect in
            let line = Rough.line(CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY), seed)
            return [ChalkStroke(path: line, color: isThick ? Paper.ink : Paper.faint, width: isThick ? 3 : 2)]
        }
        .frame(height: 4).offset(y: isThick && seed == 399 ? 2 : -2)
    }
}

private struct BoardLesson: View {
    var item: LessonItem
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    name
                    table.recordLinks(item, font: .body)
                    table.recordButton(item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 14) {
                    ArtNumber(number: item.number).frame(width: 40)
                    if !item.isNow { divider } else { Color.clear.frame(width: 2) }
                    if let icon = item.icon { ArtImage("icon." + icon).frame(width: 46, height: 46).accessibilityHidden(true) }
                    name.layoutPriority(1)
                    if !item.isNow {
                        Spacer(minLength: 4)
                        table.recordLinks(item, font: Look.shared.font(17), alignment: .trailing)
                    }
                    if item.hasMinutes { ArtView("stampDone").frame(width: 58, height: 58).accessibilityHidden(true) }
                    table.recordButton(item)
                }
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 10)
        .frame(minHeight: 92)
        .background {
            if item.isNow {
                ChalkWriting(seconds: 0.7, delay: 0.15) { rect in
                    [ChalkStroke(path: Rough.loop(rect.insetBy(dx: -7, dy: 4), 77), color: Paper.accent, width: 3.6)]
                }
            }
        }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 3) {
            if item.isNow, !typeSize.isAccessibilitySize {
                HStack(spacing: 16) {
                    subject.layoutPriority(1)
                    Spacer(minLength: 0)
                    table.recordLinks(item, font: Look.shared.font(17), alignment: .trailing, lines: 1)
                }
            } else {
                subject
            }
            if let progress = item.progress, let left = item.left {
                BoardProgress(time: item.time, progress: progress, left: left)
            } else {
                Text(place).font(.look(.subheadline)).foregroundStyle(Paper.faint)
            }
        }
    }

    private var subject: some View { Text(item.subject).font(Look.shared.font(28, relativeTo: .title2)).foregroundStyle(Paper.ink).chalked() }

    private var place: String { [item.time, item.place].filter { !$0.isEmpty }.joined(separator: "　") }

    private var divider: some View {
        Chalk { rect in [ChalkStroke(path: Rough.line(CGPoint(x: rect.midX, y: rect.minY - 12), CGPoint(x: rect.midX, y: rect.maxY + 12), item.subject.count + 40), color: Paper.faint, width: 2)] }
            .frame(width: 2)
    }
}

/// 授業のどこまで来たか
private struct BoardProgress: View {
    var time: String
    var progress: Double
    var left: Int

    var body: some View {
        HStack(spacing: 10) {
            Text(time)
            Chalk { rect in
                let start = CGPoint(x: rect.minX, y: rect.midY), end = CGPoint(x: rect.maxX, y: rect.midY)
                let here = CGPoint(x: rect.minX + rect.width * max(progress, 0.02), y: rect.midY)
                return [
                    ChalkStroke(path: Rough.line(start, end, 8), color: Paper.faint, width: 2),
                    ChalkStroke(path: Rough.line(start, here, 9), color: Paper.accent, width: 5),
                ]
            }
            .frame(minWidth: 60, maxWidth: 420).frame(height: 8)
            Text("あと\(left)分")
        }
        .font(.look(.subheadline)).monospacedDigit().foregroundStyle(Paper.ink)
        .lineLimit(1)
    }
}
