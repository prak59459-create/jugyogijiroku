import SwiftUI

/// 星図の「今日」。左に、今の空の早見盤。右に、授業の一覧。終わった授業は星になって、つながっていく。
struct StarsToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hold = SkyHold()

    var body: some View {
        if typeSize.isAccessibilitySize {
            LookScroll { large.padding(24) }
        } else {
            let sky = Heavens(month: frame.day.month, day: frame.day.day, minutes: frame.day.minutes)
            LookScroll {
                Group { if frame.isWide { wide(sky) } else { tall(sky) } }
                    .padding(.horizontal, 26).padding(.top, 6).padding(.bottom, 26)
                    .overlayPreferenceValue(SkyNoteKey.self) { SkyLayer(sky: sky, note: $0, hold: hold) }
            }
        }
    }

    private func wide(_ sky: Heavens) -> some View {
        let side = min((frame.size.width * 0.385).rounded(), 470)
        return HStack(alignment: .top, spacing: 30) {
            VStack(spacing: 20) {
                SkyPlace().frame(width: side, height: side)
                SkyCaption(sky: sky, hold: hold)
                frame.notices
                homework
            }
            .frame(width: side)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    StarsDate(day: frame.day, sky: sky, moon: 44)
                    Spacer(minLength: 0)
                    frame.badge
                }
                frame.lessons
                frame.tools
            }
        }
    }

    private func tall(_ sky: Heavens) -> some View {
        let side = min((frame.size.width * 0.47).rounded(), 420)
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 26) {
                SkyPlace().frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 20) {
                    StarsDate(day: frame.day, sky: sky, moon: 58)
                    frame.badge
                    SkyCaption(sky: sky, hold: hold, alignment: .leading)
                    frame.notices
                }
                .padding(.top, 10)
            }
            frame.lessons
            frame.tools
            homework
        }
    }

    private var homework: some View {
        frame.homework
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 22)
            .background { StarsPlate() }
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

/// 早見盤を置く所と、一覧から受け取る授業の時刻。両方がそろってから、盤を上に重ねて描く。
private struct SkyNote {
    var anchor: Anchor<CGRect>?
    var stops: [LessonStop] = []
}

private struct SkyNoteKey: PreferenceKey {
    static var defaultValue: SkyNote { SkyNote() }

    static func reduce(value: inout SkyNote, nextValue: () -> SkyNote) {
        let next = nextValue()
        value.anchor = value.anchor ?? next.anchor
        value.stops += next.stops
    }
}

private struct SkyPlace: View {
    var body: some View {
        Color.clear.anchorPreference(key: SkyNoteKey.self, value: .bounds) { SkyNote(anchor: $0) }
    }
}

private struct SkyLayer: View {
    var sky: Heavens
    var note: SkyNote
    var hold: SkyHold

    var body: some View {
        if let anchor = note.anchor {
            GeometryReader { place in
                let box = place[anchor]
                SkyDial(sky: sky, stops: note.stops, hold: hold)
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
        }
    }
}

/// 日付。左に、今日の月。
private struct StarsDate: View {
    var day: TodayDay
    var sky: Heavens
    var moon: CGFloat

    var body: some View {
        HStack(spacing: 14) {
            MoonFace(age: sky.age).frame(width: moon, height: moon)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(day.month)月\(day.day)日（\(day.weekday)）").font(Look.shared.font(30, relativeTo: .title)).foregroundStyle(Paper.ink)
                LatinText(Latin.weekday(day.weekday))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: 授業の一覧

/// 一覧の左の、星 1 つの場所
struct LessonNode {
    enum Kind {
        case past, now, next
    }

    var kind: Kind
    var place: Anchor<CGPoint>
}

struct LessonNodeKey: PreferenceKey {
    static var defaultValue: [LessonNode] { [] }

    static func reduce(value: inout [LessonNode], nextValue: () -> [LessonNode]) { value += nextValue() }
}

struct StarsLessons: View {
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(table.items.enumerated()), id: \.element.id) { index, item in
                StarsLesson(item: item, table: table, shift: StarsLessons.shift(index)).overlay(alignment: .top) { if hasLine(index) { line } }
            }
        }
        .backgroundPreferenceValue(LessonNodeKey.self) { nodes in
            GeometryReader { place in
                LessonChain(points: nodes.map { place[$0.place] }, kinds: nodes.map(\.kind))
            }
            .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .preference(key: SkyNoteKey.self, value: SkyNote(stops: table.stops))
    }

    /// 光っている行の上と下には、線を引かない
    private func hasLine(_ index: Int) -> Bool { index > 0 && !table.items[index].isNow && !table.items[index - 1].isNow }

    private var line: some View { Paper.rule.frame(height: 1).padding(.leading, typeSize.isAccessibilitySize ? 0 : 56) }

    /// 曜日ごとに、星座の形が変わる
    private static func shift(_ index: Int) -> CGFloat {
        let shapes: [[CGFloat]] = [
            [20, 36, 14, 30, 10, 34, 22, 38], [14, 30, 38, 24, 12, 26, 36, 18], [36, 18, 28, 10, 24, 38, 16, 30], [22, 38, 18, 34, 14, 36, 24, 12],
            [10, 24, 36, 20, 34, 16, 30, 38], [30, 12, 26, 38, 18, 32, 14, 28], [18, 34, 24, 12, 36, 28, 16, 38],
        ]
        let shape = shapes[Calendar.current.component(.weekday, from: Date()) % 7]
        return shape[index % shape.count]
    }
}

/// 授業の星をつなぐ線。終わった所までは金の線、これからは点線。
private struct LessonChain: View {
    var points: [CGPoint]
    var kinds: [LessonNode.Kind]

    var body: some View {
        ForEach(points.indices.dropLast(), id: \.self) { index in
            let isDone = kinds[index] == .past && kinds[index + 1] != .next
            let line = StarsThread.chain([points[index], points[index + 1]], gap: kinds[index] == .now || kinds[index + 1] == .now ? 15 : 10)
            if isDone {
                line.stroke(Paper.named("spot"), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
            } else {
                line.stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [0.1, 5]))
            }
        }
    }
}

private struct StarsLesson: View {
    var item: LessonItem
    var table: LessonTable
    var shift: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.subject).font(Look.shared.font(26, relativeTo: .title2)).foregroundStyle(Paper.ink)
                when
                table.recordLinks(item, font: .look(.subheadline))
                table.recordButton(item)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 0) {
                node.frame(width: 50, alignment: .leading)
                number.frame(width: 42, alignment: .leading)
                name
                Group { if item.isNow { now } else { rest } }.frame(maxWidth: .infinity, alignment: .leading)
                if item.hasMinutes { ArtView("stampDone").frame(width: 48, height: 48).padding(.horizontal, 8).accessibilityHidden(true) }
                table.recordButton(item)
            }
            .padding(.trailing, 6).padding(.vertical, 8)
            .frame(minHeight: 68)
            .background { if item.isNow { StarsGlow() } }
        }
    }

    private var kind: LessonNode.Kind { item.isNow ? .now : item.isOver ? .past : .next }

    private var node: some View {
        LessonStar(kind: kind).frame(width: 34, height: 34)
            .anchorPreference(key: LessonNodeKey.self, value: .center) { [LessonNode(kind: kind, place: $0)] }
            .offset(x: shift - 17)
    }

    private var number: some View {
        Text(Latin.roman(item.number)).font(Look.shared.font(21)).foregroundStyle(item.isNow ? Paper.accent : Paper.faint)
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityLabel(item.number.map { "\($0)時間目" } ?? "時間外")
    }

    private var name: some View {
        HStack(spacing: 11) {
            LookIcon(item.icon ?? "star").font(.system(size: 25)).foregroundStyle(item.color).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.subject).font(Look.shared.font(24, relativeTo: .title2)).foregroundStyle(Paper.ink).minimumScaleFactor(0.5)
                if let latin = Latin.of(item.subject) { LatinText(latin, size: 9) }
            }
            .lineLimit(1)
        }
        .frame(width: 176, alignment: .leading)
        .opacity(item.isOver && !item.isNow ? 0.8 : 1)
    }

    /// 授業中の行。残りの時間と、進み具合。
    private var now: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.time).font(.look(.subheadline))
                Spacer(minLength: 4)
                if let left = item.left { Text("あと\(left)分").font(Look.shared.font(17, relativeTo: .headline)).foregroundStyle(Paper.accent) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            LessonOrbit(ratio: item.progress ?? 0)
            table.recordLinks(item, font: .look(.subheadline), lines: 1)
        }
        .padding(.trailing, 14)
    }

    private var rest: some View {
        HStack(spacing: 12) {
            when.frame(width: item.records.isEmpty ? nil : 96, alignment: .leading)
            table.recordLinks(item, font: .look(.subheadline))
        }
    }

    private var when: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !item.time.isEmpty { Text(item.time).foregroundStyle(Paper.ink) }
            if !item.place.isEmpty { Text(item.place).foregroundStyle(Paper.faint) }
        }
        .font(.look(.subheadline))
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
    }
}

/// 授業 1 つ分の星。終わるとともり、授業中は脈を打つ。
private struct LessonStar: View {
    var kind: LessonNode.Kind

    var body: some View {
        switch kind {
        case .past:
            ZStack {
                Circle().fill(Paper.named("spot").opacity(0.2)).frame(width: 22, height: 22)
                Glint(pinch: 0.24).fill(Paper.named("spot")).frame(width: 20, height: 20)
            }
        case .now: ArtView("nowStar")
        case .next: Circle().fill(Paper.page).overlay { Circle().stroke(Paper.margin, lineWidth: 1.6) }.frame(width: 9, height: 9)
        }
    }
}

/// 授業の進み具合。点線の道の上を、星が進む。
private struct LessonOrbit: View {
    var ratio: Double

    var body: some View {
        GeometryReader { place in
            let left: CGFloat = 5, right = place.size.width - 5, here = left + (right - left) * min(max(ratio, 0), 1), y = place.size.height / 2
            Path { path in
                path.move(to: CGPoint(x: here, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
            }
            .stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [0.1, 5]))
            Capsule().fill(Paper.named("spot")).frame(width: max(here - left, 0.1), height: 2.2).position(x: (left + here) / 2, y: y)
            Glint(pinch: 0.24).fill(Paper.named("spot")).frame(width: 18, height: 18).position(x: here, y: y)
        }
        .frame(height: 16)
    }
}
