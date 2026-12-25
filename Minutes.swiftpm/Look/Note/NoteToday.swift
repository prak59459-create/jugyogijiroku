import MinutesArt
import SwiftUI

/// ノートの「今日」。左に時間割、右に日付のはんこと、付せんと、切り取ったメモ。
struct NoteToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LookScroll {
            if typeSize.isAccessibilitySize {
                large.padding(24)
            } else {
                Group { if frame.isWide { wide } else { tall } }
                    .frame(maxWidth: .infinity, minHeight: max(frame.size.height, 200), alignment: .topLeading)
                    .background { NoteBinding() }
            }
        }
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 0) {
                head.frame(height: 82).background(alignment: .bottom) { NoteDoubleRule() }
                frame.lessons
                frame.tools.padding(.top, 18).padding(.leading, NoteToday.start)
            }
            VStack(alignment: .leading, spacing: 26) {
                NoteStamp(day: frame.day).frame(maxWidth: .infinity, alignment: .trailing)
                frame.notices
                memo
                corner
            }
            .frame(width: 330)
        }
        .padding(.leading, 36).padding(.trailing, 30).padding(.top, 6).padding(.bottom, 26)
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 0) {
            head.frame(height: 122).overlay(alignment: .topTrailing) { NoteStamp(day: frame.day, size: 122).padding(.trailing, 2) }
                .background(alignment: .bottom) { NoteDoubleRule() }
            frame.lessons.padding(.top, 12)
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 18) { frame.notices }
                frame.tools
                memo
                corner
            }
            .padding(.leading, NoteToday.start).padding(.top, 20)
        }
        .padding(.leading, 36).padding(.trailing, 32).padding(.top, 6).padding(.bottom, 26)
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

    /// 縦線の右の、書き始める所
    private static var start: CGFloat { 68 }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 26) {
            LookTitle("今日の授業", .page)
            frame.badge
            Spacer(minLength: 0)
        }
        .padding(.leading, NoteToday.start).padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var memo: some View {
        frame.homework
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 20)
            .background {
                MemoSheet().fill(Paper.card)
                    .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
                    .shadow(color: .black.opacity(0.13), radius: 6, y: 5)
            }
            .overlay(alignment: .top) { WashiTape(color: Paper.named("hlB")).frame(width: 112, height: 26).rotationEffect(.degrees(-2)).offset(y: -11) }
            .padding(.top, 8)
    }

    private var corner: some View { NoteFlipbook().frame(maxWidth: .infinity, alignment: .trailing) }
}

/// 時間割の上の、二重の罫線。紙の左の端まで引く。
private struct NoteDoubleRule: View {
    var body: some View {
        VStack(spacing: 3) {
            Paper.rule.frame(height: 1.5)
            Paper.rule.frame(height: 1.5)
        }
        .padding(.leading, -36).padding(.trailing, -14)
    }
}

/// 今日の授業を、罫線の上に書く
struct NoteLessons: View {
    var table: LessonTable

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(table.items.enumerated()), id: \.element.id) { index, item in
                NoteLesson(item: item, table: table, delay: 0.1 + Double(index) * 0.07)
            }
        }
    }
}

private struct NoteLesson: View {
    var item: LessonItem
    var table: LessonTable
    var delay: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                name
                table.recordLinks(item, font: .body)
                table.recordButton(item)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Paper.rule.frame(height: 1.5) }
        } else {
            HStack(spacing: 22) {
                ArtNumber(number: item.number).frame(width: 46)
                row
            }
            .background(alignment: .bottom) { lines }
        }
    }

    private var row: some View {
        HStack(spacing: 14) {
            if let icon = item.icon { ArtImage("icon." + icon).frame(width: 46, height: 46).accessibilityHidden(true) }
            name.layoutPriority(1)
            if !item.isNow {
                Spacer(minLength: 4)
                table.recordLinks(item, font: Look.shared.font(17), alignment: .trailing)
            }
            if item.hasMinutes { ArtView("stampDone").frame(width: 62, height: 62).accessibilityHidden(true) }
            table.recordButton(item)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 92)
        .background { if item.isNow { Sticky(color: Paper.named("hlY")).padding(.leading, -12).padding(.trailing, -14).padding(.vertical, 3).rotationEffect(.degrees(-0.3)) } }
    }

    /// 1 つの授業に、罫線を 2 本
    private var lines: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Paper.rule.opacity(0.55).frame(height: 1)
            Spacer(minLength: 0)
            Paper.rule.frame(height: 1.5)
        }
        .padding(.leading, -36).padding(.trailing, -14)
    }

    private var subject: some View {
        Text(item.subject).font(Look.shared.font(28, relativeTo: .title2)).foregroundStyle(Paper.ink)
            .padding(.horizontal, item.isNow ? 0 : 4)
            .background(alignment: .bottom) {
                if !item.isNow { Marker(color: item.color.opacity(Look.shared.isNight ? 0.45 : 0.27), delay: delay).frame(height: 15).padding(.horizontal, -5) }
            }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 4) {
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
                NoteProgress(time: item.time, progress: progress, left: left)
            } else if !place.isEmpty {
                Text(place).font(.look(.subheadline)).foregroundStyle(Paper.faint)
            }
        }
    }

    private var place: String { [item.time, item.place].filter { !$0.isEmpty }.joined(separator: "　") }
}

/// 鉛筆が、授業の進んだ所まで線を引く
private struct NoteProgress: View {
    var time: String
    var progress: Double
    var left: Int

    var body: some View {
        HStack(spacing: 12) {
            Text(time)
            GeometryReader { place in
                let width = place.size.width, here = width * min(max(progress, 0.04), 1)
                Capsule().fill(Paper.ink.opacity(0.28)).frame(height: 2).offset(y: place.size.height / 2 - 1)
                Capsule().fill(Paper.ink).frame(width: here, height: 4).offset(y: place.size.height / 2 - 2)
                ArtImage("pencil").frame(width: 50, height: 40).offset(x: here - 2, y: place.size.height / 2 - 38)
            }
            .frame(minWidth: 60, maxWidth: 420).frame(height: 10)
            Text("あと\(left)分")
        }
        .font(.look(.subheadline)).monospacedDigit().foregroundStyle(Paper.ink)
        .lineLimit(1)
    }
}

/// 日付のはんこ。アプリを開いた時に押す。触ると、押し直す。
struct NoteStamp: View {
    var day: TodayDay
    var size: CGFloat = 150
    /// 押し終わった日付
    @State private var pressed = 0
    @State private var turn = 0
    @MainActor private static var shown = 0

    var body: some View {
        let today = day.month * 100 + day.day, isPressed = pressed == today || !Look.shared.moves
        ZStack {
            mark.opacity(isPressed ? 1 : 0).scaleEffect(isPressed ? 1 : 1.04)
            if turn > 0, Look.shared.moves { ArtView("stamper", turn: turn).frame(width: 150, height: 206).offset(y: -78) }
        }
        .frame(width: 150, height: 150)
        .scaleEffect(size / 150)
        .frame(width: size, height: size)
        .contentShape(.circle)
        .onTapGesture { press(today) }
        .task(id: Look.shared.isOpening) {
            guard !Look.shared.isOpening else { return }
            if NoteStamp.shown == today || !Look.shared.moves { pressed = today } else { press(today) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
        .accessibilityAddTraits(.isStaticText)
    }

    private func press(_ today: Int) {
        guard Look.shared.moves else { return pressed = today }
        NoteStamp.shown = today
        pressed = 0
        turn += 1
        Task {
            try? await Task.sleep(for: .milliseconds(330))
            withAnimation(.easeOut(duration: 0.1)) { pressed = today }
        }
    }

    private var mark: some View {
        ZStack {
            Circle().strokeBorder(Paper.record, lineWidth: 4.5).padding(3)
            Circle().strokeBorder(Paper.record, lineWidth: 1.6).padding(11)
            VStack(spacing: 42) {
                Paper.record.frame(width: 118, height: 3)
                Paper.record.frame(width: 118, height: 3)
            }
            Text(day.weekday + "曜日").font(Look.shared.font(20)).offset(y: -43)
            digits.offset(y: 1)
            Text(rest).font(Look.shared.font(17)).offset(y: 43)
        }
        .foregroundStyle(Paper.record)
        .mask { Grain(name: "chalk", scale: 0.6).overlay(Color.black.opacity(0.62)) }
        .rotationEffect(.degrees(-9))
    }

    private var rest: String { day.left > 0 ? "のこり\(day.left)" : day.isOver ? "おわり" : "おやすみ" }

    private var digits: some View {
        let names: [String] = String(day.month).map { String($0) } + ["dot"] + String(day.day).map { String($0) }
        return HStack(spacing: 3) {
            ForEach(Array(names.enumerated()), id: \.offset) { item in
                ArtImage("stamp." + item.element).frame(width: 21, height: 35).padding(.horizontal, item.element == "dot" ? -6 : 0)
            }
        }
    }
}

/// ページの角の、パラパラ漫画。触ると動く。
struct NoteFlipbook: View {
    @State private var turn = 0

    var body: some View {
        ArtView("flipbook", turn: turn).frame(width: 156, height: 134)
            .contentShape(.rect)
            .onTapGesture { turn += 1 }
            .accessibilityHidden(true)
    }
}
