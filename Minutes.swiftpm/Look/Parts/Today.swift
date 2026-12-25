import SwiftUI

/// 今日の授業 1 つ
public struct LessonItem: Identifiable {
    /// 録音や議事録
    public struct Record: Identifiable {
        public var id: String
        public var title: String
        public var icon: String

        public init(id: String, title: String, icon: String) {
            self.id = id
            self.title = title
            self.icon = icon
        }
    }

    public var id: String
    /// 何時間目か
    public var number: Int?
    public var subject: String
    public var icon: String?
    public var color: Color
    public var time: String
    /// 始まりと終わり（0 時からの分）
    public var start: Int?
    public var end: Int?
    public var place: String
    /// 授業中なら、どこまで進んだか（0 から 1）と、残りの分
    public var progress: Double?
    public var left: Int?
    public var isOver: Bool
    /// 議事録ができている
    public var hasMinutes: Bool
    /// 時間割にあり、ここから録音できる
    public var isPlanned: Bool
    public var records: [Record]

    public init(
        id: String, number: Int?, subject: String, icon: String?, color: Color, time: String, start: Int? = nil, end: Int? = nil, place: String,
        progress: Double? = nil, left: Int? = nil, isOver: Bool = false, hasMinutes: Bool = false, isPlanned: Bool = true, records: [Record] = []
    ) {
        self.id = id
        self.number = number
        self.subject = subject
        self.icon = icon
        self.color = color
        self.time = time
        self.start = start
        self.end = end
        self.place = place
        self.progress = progress
        self.left = left
        self.isOver = isOver
        self.hasMinutes = hasMinutes
        self.isPlanned = isPlanned
        self.records = records
    }

    public var isNow: Bool { progress != nil }
}

/// 今日の日付と、授業の進み具合
public struct TodayDay {
    public var month: Int
    public var day: Int
    /// 「金」など
    public var weekday: String
    /// 「12月25日（金）」
    public var label: String
    /// まだ終わっていない授業の数
    public var left: Int
    /// 今日の授業の数
    public var count: Int
    /// 今の時刻（0 時からの分）
    public var minutes: Int

    public init(month: Int, day: Int, weekday: String, label: String, left: Int, count: Int, minutes: Int) {
        self.month = month
        self.day = day
        self.weekday = weekday
        self.label = label
        self.left = left
        self.count = count
        self.minutes = minutes
    }

    /// 全部の授業が終わった
    var isOver: Bool { count > 0 && left == 0 }
}

/// 1 つの授業が、1 日のどこにあるか。一覧から、時計や路線図へ渡す。
struct LessonStop: Equatable {
    var number: Int?
    var subject: String
    var color: Color
    var start: Int
    var end: Int
    var isOver: Bool
    var isNow: Bool
}

struct LessonStopKey: PreferenceKey {
    static var defaultValue: [LessonStop] { [] }

    static func reduce(value: inout [LessonStop], nextValue: () -> [LessonStop]) { value += nextValue() }
}

/// 時計やカセットのように、一覧の時刻を見て描く絵の、置き場所と時刻。両方がそろってから、上に重ねて描く。
struct LessonNote {
    var anchor: Anchor<CGRect>?
    var stops: [LessonStop] = []
}

struct LessonNoteKey: PreferenceKey {
    static var defaultValue: LessonNote { LessonNote() }

    static func reduce(value: inout LessonNote, nextValue: () -> LessonNote) {
        let next = nextValue()
        value.anchor = value.anchor ?? next.anchor
        value.stops += next.stops
    }
}

/// 一覧の時刻を見て描く絵を、置く所。絵は、外側の lessonPicture が描く。
struct LessonPlace: View {
    var body: some View {
        Color.clear.anchorPreference(key: LessonNoteKey.self, value: .bounds) { LessonNote(anchor: $0) }
    }
}

extension View {
    /// LessonPlace の所に、授業の時刻を渡して絵を描く
    func lessonPicture<Picture: View>(@ViewBuilder _ picture: @escaping ([LessonStop]) -> Picture) -> some View {
        overlayPreferenceValue(LessonNoteKey.self) { note in
            if let anchor = note.anchor {
                GeometryReader { place in
                    let box = place[anchor]
                    picture(note.stops).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                }
            }
        }
    }
}

/// 縦長の「今日」の並べ方。左に大きな絵、右にお知らせ。絵の下まで来たら、残りのお知らせは、時間割の下に 2 列で並べる。
/// 中身の順は、絵、絵の右のいちばん上に置く物、時間割、道具、お知らせ（いくつでも）。
struct TodayFlow: Layout {
    /// 左の絵の幅
    var side: CGFloat
    var spacing: CGFloat = 22

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? 780
        return CGSize(width: width, height: boxes(width, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for (subview, box) in zip(subviews, boxes(bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + box.minX, y: bounds.minY + box.minY), anchor: .topLeading, proposal: ProposedViewSize(box.size))
        }
    }

    private func boxes(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        guard subviews.count >= 4 else { return [] }
        var boxes = [CGRect](repeating: .zero, count: subviews.count)
        func put(_ index: Int, x: CGFloat, y: CGFloat, width: CGFloat) {
            let height = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            boxes[index] = CGRect(x: x, y: y, width: width, height: height)
        }
        let right = side + spacing, narrow = width - right
        put(0, x: 0, y: 0, width: side)
        put(1, x: right, y: 0, width: narrow)
        var low = boxes[1].maxY, later: [Int] = []
        for index in 4..<subviews.count {
            put(index, x: right, y: low > 0 ? low + spacing * 0.8 : 0, width: narrow)
            // 絵の下の端を大きくこえるなら、後にする
            if later.isEmpty, boxes[index].maxY < boxes[0].maxY + 60 || index == 4 { low = boxes[index].maxY } else { later.append(index) }
        }
        put(2, x: 0, y: max(boxes[0].maxY, low) + spacing, width: width)
        put(3, x: 0, y: boxes[2].maxY + spacing * 0.8, width: width)
        let half = (width - spacing) / 2
        var ends = [boxes[3].maxY + spacing, boxes[3].maxY + spacing]
        for index in later {
            // 短い方の列に置く
            let column = ends[1] < ends[0] ? 1 : 0
            put(index, x: column == 0 ? 0 : half + spacing, y: ends[column], width: half)
            ends[column] = boxes[index].maxY + spacing * 0.8
        }
        return boxes
    }
}

/// 漢字の数字（99 まで）
func kanji(_ number: Int) -> String {
    let ones = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    guard (1...99).contains(number) else { return number == 0 ? "〇" : String(number) }
    let tens = number / 10, rest = ones[number % 10]
    return tens == 0 ? rest : (tens == 1 ? "" : ones[tens]) + "十" + rest
}

/// 「今日」の画面の並べ方。中身は、アプリの側で作って渡す。
public struct TodayFrame<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var day: TodayDay
    var size: CGSize
    /// 続けて録った日数
    var badge: Badge
    var notices: Notices
    var lessons: Lessons
    var tools: Tools
    var homework: Homework

    public init(
        day: TodayDay, size: CGSize, @ViewBuilder badge: () -> Badge, @ViewBuilder notices: () -> Notices,
        @ViewBuilder lessons: () -> Lessons, @ViewBuilder tools: () -> Tools, @ViewBuilder homework: () -> Homework
    ) {
        self.day = day
        self.size = size
        self.badge = badge()
        self.notices = notices()
        self.lessons = lessons()
        self.tools = tools()
        self.homework = homework()
    }

    var isWide: Bool { size.width > 900 }

    public var body: some View {
        switch Look.shared.design {
        case .board: BoardToday(frame: self)
        case .note: NoteToday(frame: self)
        case .station: StationToday(frame: self)
        case .stars: StarsToday(frame: self)
        case .tape: TapeToday(frame: self)
        case .ink: InkToday(frame: self)
        default: plain
        }
    }

    private var plain: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
        return LookScroll {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    LookTitle(day.label, .page)
                    Spacer()
                    badge
                }
                layout {
                    VStack(spacing: 16) {
                        notices
                        VStack(spacing: 0) {
                            lessons
                            tools.padding(16)
                        }
                        .lookCard()
                    }
                    homework
                }
            }
            .padding(24)
        }
    }
}

/// 授業がない日や、時間割がまだない時
public struct LookNoLessons<Actions: View>: View {
    var text: String
    var actions: Actions

    public init(_ text: String, @ViewBuilder actions: () -> Actions) {
        self.text = text
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 18) {
            if ArtBook.has(Look.shared.design.rawValue, "empty.today") { ArtView("empty.today").frame(maxWidth: 380, maxHeight: 240).accessibilityHidden(true) }
            Text(text).font(Look.shared.font(20, relativeTo: .title3)).multilineTextAlignment(.center)
            actions
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }
}

/// 今日の授業の一覧
public struct LessonTable: View {
    var items: [LessonItem]
    /// 録音中は、新しく始められない
    var canRecord: Bool
    var record: (LessonItem) -> Void
    var open: (String) -> Void

    public init(items: [LessonItem], canRecord: Bool, record: @escaping (LessonItem) -> Void, open: @escaping (String) -> Void) {
        self.items = items
        self.canRecord = canRecord
        self.record = record
        self.open = open
    }

    public var body: some View {
        switch Look.shared.design {
        case .board: BoardLessons(table: self)
        case .note: NoteLessons(table: self)
        case .station: StationLessons(table: self)
        case .stars: StarsLessons(table: self)
        case .tape: TapeLessons(table: self)
        case .ink: InkLessons(table: self)
        default:
            VStack(spacing: 0) {
                ForEach(items) { item in
                    PlainLesson(item: item, table: self)
                    Divider()
                }
            }
        }
    }

    /// 時刻の決まっている授業
    var stops: [LessonStop] {
        items.compactMap { item in
            guard let start = item.start, let end = item.end else { return nil }
            return LessonStop(number: item.number, subject: item.subject, color: item.color, start: start, end: end, isOver: item.isOver, isNow: item.isNow)
        }
    }

    /// 録音のボタン。どのデザインでも、同じ名前で読み上げる。
    @ViewBuilder func recordButton(_ item: LessonItem) -> some View {
        if item.isPlanned {
            let button = Button { record(item) } label: { LookLabel("録音", icon: "mic.fill").fixedSize() }
            if item.isNow {
                button.buttonStyle(.lookMain(Paper.record)).controlSize(.large).disabled(!canRecord)
            } else {
                button.buttonStyle(.look).disabled(!canRecord)
            }
        }
    }

    func recordLinks(_ item: LessonItem, font: Font, alignment: HorizontalAlignment = .leading, lines: Int = 2, color: Color? = nil) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            ForEach(item.records) { entry in
                Button { open(entry.id) } label: {
                    LookLabel(entry.title, icon: entry.icon).font(font).multilineTextAlignment(.leading).lineLimit(lines)
                        .padding(.vertical, 6).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(color ?? Paper.pen)
                .padding(.vertical, -4)
            }
        }
    }
}

private struct PlainLesson: View {
    var item: LessonItem
    var table: LessonTable

    var body: some View {
        HStack(spacing: 16) {
            Text(item.number.map { String($0) } ?? "–").font(.title2.bold()).frame(width: 44)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.subject).font(.title3.bold())
                Text(item.time + "　" + item.place).font(.look(.subheadline)).foregroundStyle(Paper.faint)
                table.recordLinks(item, font: .subheadline)
            }
            Spacer()
            table.recordButton(item)
        }
        .padding(16)
    }
}
