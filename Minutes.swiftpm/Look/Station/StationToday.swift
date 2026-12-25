import SwiftUI

/// 駅の「今日」。次の授業の駅名標と、発車の案内板。下には、1 日の路線とホーム。
struct StationToday<Badge: View, Notices: View, Lessons: View, Tools: View, Homework: View>: View {
    var frame: TodayFrame<Badge, Notices, Lessons, Tools, Homework>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            LookScroll { large.padding(24) }
        } else {
            LookScroll {
                Group { if frame.isWide { wide } else { tall } }
                    .padding(.horizontal, 28).padding(.top, StationSign.drop).padding(.bottom, 26)
            }
            .padding(.bottom, StationDay.height)
            .overlayPreferenceValue(LessonStopKey.self, alignment: .bottom) { stops in
                StationDay(stops: stops.sorted { $0.start < $1.start }, minutes: frame.day.minutes)
            }
        }
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 16) {
                frame.lessons
                frame.tools
            }
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 18) {
                    StationClock(minutes: frame.day.minutes).frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 10) {
                        StationDate(day: frame.day)
                        frame.badge
                    }
                }
                frame.notices
                StationTicket { frame.homework }
            }
            .frame(width: 324)
        }
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 18) {
            frame.lessons
            frame.tools
            HStack(spacing: 20) {
                StationClock(minutes: frame.day.minutes).frame(width: 104, height: 104)
                StationDate(day: frame.day)
                Spacer(minLength: 0)
                frame.badge
            }
            frame.notices
            StationTicket { frame.homework }
        }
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

/// 時計の横の、日付
private struct StationDate: View {
    var day: TodayDay

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(day.month)月\(day.day)日").font(Look.shared.font(30, relativeTo: .title))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(day.weekday + "曜日").font(Look.shared.font(19, relativeTo: .title3))
                Text(english).font(.system(size: 14)).foregroundStyle(Paper.faint)
            }
        }
        .foregroundStyle(Paper.ink)
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
        .accessibilityAddTraits(.isStaticText)
    }

    private var english: String {
        let names: [String: String] = ["日": "Sunday", "月": "Monday", "火": "Tuesday", "水": "Wednesday", "木": "Thursday", "金": "Friday", "土": "Saturday"]
        return names[day.weekday] ?? ""
    }
}

// MARK: 発車の案内

/// 今日の授業。上に次の駅の駅名標、下に案内板。
struct StationLessons: View {
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 0) { rows }.environment(\.lookSurface, .plate).padding(.horizontal, 16).background { StationPlate() }
        } else {
            VStack(spacing: 16) {
                if table.items.contains(where: \.isPlanned) { StationSign(items: table.items.filter(\.isPlanned)) }
                board
            }
            .preference(key: LessonStopKey.self, value: stops)
        }
    }

    private var stops: [LessonStop] {
        table.items.compactMap { item in
            guard let start = item.start, let end = item.end else { return nil }
            return LessonStop(number: item.number, subject: item.subject, start: start, end: end, isOver: item.isOver, isNow: item.isNow)
        }
    }

    private var board: some View {
        let left = table.items.filter { $0.isPlanned && !$0.isOver }.count
        return VStack(spacing: 0) {
            HStack(spacing: 9) {
                LookIcon("today", color: Paper.named("sign")).font(.system(size: 16))
                Text("今日の授業").font(Look.shared.font(17, relativeTo: .headline)).foregroundStyle(Paper.named("onPlate")).accessibilityAddTraits(.isHeader)
                Text("Departures").font(.system(size: 12)).foregroundStyle(Paper.named("plateFaint")).accessibilityHidden(true)
                Spacer(minLength: 0)
                if left > 0 { Text("あと\(left)時間").font(Look.shared.font(15, relativeTo: .subheadline)).foregroundStyle(Paper.named("sign")) }
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
            VStack(spacing: 0) { rows }
                .background { StationLED() }
                .clipShape(.rect(cornerRadius: 5))
        }
        .padding(10)
        .background { StationPlate() }
        .environment(\.lookSurface, .plate)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var rows: some View {
        ForEach(Array(table.items.enumerated()), id: \.element.id) { index, item in
            if index > 0 { Paper.named("plateDark").frame(height: 2) }
            StationLesson(item: item, table: table)
        }
    }
}

/// 案内板の 1 行
private struct StationLesson: View {
    var item: LessonItem
    var table: LessonTable
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.subject).font(Look.shared.font(26, relativeTo: .title2)).foregroundStyle(Paper.named("onPlate"))
                middle
                table.recordButton(item)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 13) {
                number
                time
                name
                middle.frame(maxWidth: .infinity, alignment: .leading)
                if item.hasMinutes { ArtView("stampDone").frame(width: 50, height: 50).accessibilityHidden(true) }
                table.recordButton(item)
            }
            .padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 6)
            .frame(minHeight: 60)
            .background { if item.isNow { light } }
        }
    }

    /// 今の授業の行だけ、地が光る
    private var light: some View {
        LinearGradient(colors: [Paper.named("led").opacity(0.24), Paper.named("led").opacity(0.07)], startPoint: .leading, endPoint: .trailing)
    }

    private var number: some View {
        RoundedRectangle(cornerRadius: 6).fill(item.color)
            .overlay {
                HStack(spacing: 0) {
                    if let number = item.number {
                        ForEach(Array(String(number).enumerated()), id: \.offset) { letter in
                            Color(cgColor: digit).mask { ArtImage(stencil: "digit.\(letter.element)") }.frame(width: 15.5, height: 27)
                        }
                    } else {
                        Color(cgColor: digit).frame(width: 14, height: 4)
                    }
                }
            }
            .frame(width: 36, height: 36)
            .opacity(isPast ? 0.6 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.number.map { "\($0)時間目" } ?? "時間外")
    }

    /// 夜の科目の色は明るいので、数字を濃くする
    private var digit: CGColor { Look.shared.palette.cg(Look.shared.isNight ? "plateDark" : "white") }

    private var isPast: Bool { item.isOver && !item.isNow }

    private var time: some View {
        let start: String = item.time.split(whereSeparator: { "–-".contains($0) }).first.map { String($0) } ?? ""
        return Text(start).font(Look.shared.dots(27, relativeTo: .title2)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(Paper.named(isPast ? "plateFaint" : "led"))
            .frame(width: 78, alignment: .trailing)
            .accessibilityLabel(item.time)
    }

    private var name: some View {
        HStack(spacing: 9) {
            if let icon = item.icon { LookIcon(icon).font(.system(size: 21)).foregroundStyle(Paper.named("onPlate")) }
            Text(item.subject).font(Look.shared.font(25, relativeTo: .title2)).foregroundStyle(Paper.named("onPlate")).lineLimit(1).minimumScaleFactor(0.5)
        }
        .opacity(isPast ? 0.72 : 1)
        .frame(minWidth: 96, maxWidth: 156, alignment: .leading)
    }

    private var middle: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let progress = item.progress, let left = item.left {
                Text("停車中　あと\(left)分").font(Look.shared.dots(17, relativeTo: .headline)).foregroundStyle(Paper.named("ledGreen")).lineLimit(1).minimumScaleFactor(0.7)
                Capsule().fill(Color.white.opacity(0.16))
                    .overlay(alignment: .leading) {
                        GeometryReader { place in Capsule().fill(Paper.named("led")).frame(width: max(place.size.width * min(max(progress, 0), 1), 5)) }
                    }
                    .frame(height: 5)
            }
            table.recordLinks(item, font: .look(.subheadline), lines: item.isNow ? 1 : 2, color: Paper.named("ledBlue"))
            if item.records.isEmpty, !item.isNow, !item.place.isEmpty {
                Text(item.place).font(Look.shared.dots(16)).foregroundStyle(Paper.named("plateFaint")).lineLimit(2)
            }
        }
    }
}

// MARK: 駅名標

/// 次の授業の駅名標。授業中は、電車が次の駅へ向かって走っていく。
struct StationSign: View {
    var items: [LessonItem]
    /// 上の路線図から、つり下げる長さ
    static let drop: CGFloat = 18

    private struct Place {
        var name: String
        var item: LessonItem?
        var before: String
        var after: String
        /// 駅の番号
        var number: Int
    }

    private var place: Place {
        let index = items.firstIndex { $0.isNow } ?? items.firstIndex { !$0.isOver } ?? items.count
        let here: LessonItem? = index < items.count ? items[index] : nil
        let after: String = index + 1 < items.count ? items[index + 1].subject : here == nil ? "おうち" : "放課後"
        return Place(name: here?.subject ?? "放課後", item: here, before: index > 0 ? items[index - 1].subject : "おうち", after: after, number: here?.number ?? index + 1)
    }

    var body: some View {
        let place = self.place, yomi = Yomi.of(place.name)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                names(place, yomi).padding(.horizontal, 128)
                HStack(alignment: .top) {
                    code(place, yomi)
                    Spacer(minLength: 0)
                    if let item = place.item { StationWhen(item: item) }
                }
            }
            .padding(.horizontal, 18).padding(.top, 11).padding(.bottom, 9)
            band(place)
            neighbors(place, yomi).padding(.horizontal, 18).padding(.vertical, 8)
        }
        .foregroundStyle(Paper.named("signInk"))
        .background { panel }
        .background(alignment: .top) { poles }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(place))
        .accessibilityAddTraits(.isStaticText)
    }

    private func label(_ place: Place) -> String {
        guard let item = place.item else { return "今日の授業は終わりました" }
        return item.isNow ? "今は\(item.subject)、あと\(item.left ?? 0)分" : "次は\(item.subject)、\(item.time)"
    }

    private func names(_ place: Place, _ yomi: Yomi) -> some View {
        VStack(spacing: 1) {
            Text(yomi.kana).font(Look.shared.font(16, relativeTo: .subheadline)).kerning(6)
            Text(place.name).font(Look.shared.font(50, relativeTo: .largeTitle)).kerning(place.name.count < 5 ? 14 : 2)
        }
        .lineLimit(1).minimumScaleFactor(0.35)
        .frame(maxWidth: .infinity)
    }

    /// 駅番号。線の色で囲み、科目の頭文字と、何時間目かを書く。
    private func code(_ place: Place, _ yomi: Yomi) -> some View {
        VStack(spacing: 0) {
            Text(yomi.code).font(Look.shared.font(17))
            Text(String(format: "%02d", place.number)).font(Look.shared.font(22))
        }
        .foregroundStyle(Paper.named("dark"))
        .frame(width: 56, height: 62)
        .background { RoundedRectangle(cornerRadius: 12).fill(Paper.named("faceW")).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(place.item?.color ?? Paper.named("line"), lineWidth: 6) } }
        .padding(.top, 5)
    }

    private func band(_ place: Place) -> some View {
        StationArrow().fill(Paper.named("line"))
            .overlay { Paper.named("sign").frame(width: 28) }
            .overlay {
                GeometryReader { room in
                    if let progress = place.item?.progress {
                        let start = room.size.width / 2 + 16, end = room.size.width - 106
                        ArtImage("train").frame(width: 70, height: 27.6).position(x: start + (end - start) * min(max(progress, 0), 1) + 35, y: 0)
                    }
                }
            }
            .frame(height: 25)
    }

    private func neighbors(_ place: Place, _ yomi: Yomi) -> some View {
        ZStack {
            Text(yomi.roman).font(.system(size: 15))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(place.before).font(Look.shared.font(17))
                Text(Yomi.of(place.before).roman).font(.system(size: 12.5)).opacity(0.75)
                Spacer(minLength: 90)
                Text(Yomi.of(place.after).roman).font(.system(size: 12.5)).opacity(0.75)
                Text(place.after).font(Look.shared.font(17))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }

    private var panel: some View {
        let light: Double = Look.shared.isNight ? 0.07 : 0.9
        return RoundedRectangle(cornerRadius: 9).fill(Paper.named("signBack"))
            .overlay { RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [.white.opacity(light), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Paper.named("steelDark"), lineWidth: 4) }
            .shadow(color: .black.opacity(0.2), radius: 7, y: 5)
    }

    /// 天井からつる棒
    private var poles: some View {
        HStack {
            StationPole()
            Spacer()
            StationPole()
        }
        .padding(.horizontal, 90)
        .offset(y: 2 - StationSign.drop)
    }
}

/// 看板をつる棒
struct StationPole: View {
    var body: some View {
        LinearGradient(colors: [Paper.named("standLight"), Paper.named("stand")], startPoint: .leading, endPoint: .trailing).frame(width: 8, height: StationSign.drop)
    }
}

/// 右の端がとがった帯
private struct StationArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX - 36, y: rect.minY), CGPoint(x: rect.maxX - 20, y: rect.midY), CGPoint(x: rect.maxX - 36, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        path.closeSubpath()
        return path
    }
}

/// 駅名標の右上の、時刻と残りの分
private struct StationWhen: View {
    var item: LessonItem

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(item.time).font(Look.shared.font(18, relativeTo: .headline)).monospacedDigit()
            if !item.place.isEmpty { Text(item.place).font(.system(size: 13)).opacity(0.75) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if let left = item.left {
                    Text("あと").font(Look.shared.font(14))
                    Text("\(left)").font(Look.shared.font(26)).monospacedDigit().foregroundStyle(Paper.named(Look.shared.isNight ? "led" : "record"))
                    Text("分").font(Look.shared.font(14))
                } else {
                    Text("つぎは").font(Look.shared.font(14))
                    Image(systemName: "arrowtriangle.right.fill").font(.system(size: 11)).foregroundStyle(Paper.named("line"))
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: 124, alignment: .trailing)
    }
}

// MARK: 切符

/// 切符の形の囲み。左右に、半円の切り欠き。
struct StationTicket<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .environment(\.lookSurface, .paper)
            .foregroundStyle(Paper.named("dark"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 20)
            .background {
                TicketShape().fill(Paper.named("ticket"))
                    .overlay { ArtTiling(name: "tile.wave").clipShape(TicketShape()) }
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 3)
            }
    }
}

struct TicketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notch: CGFloat = 9, corner: CGFloat = 6
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + corner, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: corner)
        path.addArc(center: CGPoint(x: rect.maxX, y: rect.midY), radius: notch, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: corner)
        path.addArc(center: CGPoint(x: rect.minX, y: rect.midY), radius: notch, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: corner)
        path.closeSubpath()
        return path
    }
}

// MARK: 1 日の路線

/// 1 つの授業が、1 日の路線のどこにあるか
struct LessonStop: Equatable {
    var number: Int?
    var subject: String
    var start: Int
    var end: Int
    var isOver: Bool
    var isNow: Bool
}

struct LessonStopKey: PreferenceKey {
    static var defaultValue: [LessonStop] { [] }

    static func reduce(value: inout [LessonStop], nextValue: () -> [LessonStop]) { value += nextValue() }
}

/// 画面の下の、1 日の路線。電車は、今の時刻の所にいる。右の端のホームに、駅長のねこ。
struct StationDay: View {
    static let height: CGFloat = 58
    var stops: [LessonStop]
    var minutes: Int
    /// ねこにさわった回数
    @State private var salutes = 0

    var body: some View {
        GeometryReader { place in
            let width = place.size.width, y: CGFloat = 23, train = at(minutes, width)
            Paper.named("line").frame(width: width, height: 8).position(x: width / 2, y: y)
            Paper.named("steel").frame(width: max(train, 1), height: 8).position(x: train / 2, y: y)
            ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                let x = at(stop.start, width)
                StationDot(color: Paper.named(stop.isNow ? "sign" : stop.isOver ? "steelLight" : "faceW"), size: 21).position(x: x, y: y)
                name(stop).frame(width: room(after: index, width)).position(x: x, y: 45)
            }
            ArtImage("train").frame(width: 92, height: 36.2).position(x: train - 34, y: y - 16.500)
            express(width)
            platform.position(x: width - 92, y: 62)
            cat.position(x: width - 82, y: -5)
        }
        .frame(height: StationDay.height)
        .background { Paper.card.shadow(color: .black.opacity(0.14), radius: 5, y: -2).ignoresSafeArea(edges: .bottom) }
        .accessibilityHidden(true)
    }

    private func name(_ stop: LessonStop) -> some View {
        let number: String = stop.number.map { "\($0) " } ?? ""
        return Text(number + stop.subject).font(Look.shared.font(14)).lineLimit(1).minimumScaleFactor(0.55)
            .foregroundStyle(stop.isOver ? Paper.faint : Paper.ink)
    }

    private var platform: some View { ArtImage("platform.end").frame(width: 220, height: 60) }

    private var cat: some View {
        ArtView("cat", turn: salutes).frame(width: 96, height: 101)
            .contentShape(.rect)
            .onTapGesture { if Look.shared.moves { salutes += 1 } }
    }

    /// ねこが敬礼すると、急行が通りすぎる
    private func express(_ width: CGFloat) -> some View {
        ArtImage("train").frame(width: 122, height: 48)
            .keyframeAnimator(initialValue: -140.0, trigger: salutes) { train, x in
                train.position(x: x, y: -1)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-140.0, duration: 0.45)
                    LinearKeyframe(Double(width) + 160, duration: 1.15)
                    MoveKeyframe(-140.0)
                }
            }
    }

    /// 時刻から、横の場所。初めの授業の少し前から、最後の授業の後まで。
    private func at(_ minute: Int, _ width: CGFloat) -> CGFloat {
        let first = Double(stops.first?.start ?? 510), last = Double(max(stops.last?.end ?? 960, (stops.first?.start ?? 510) + 60))
        let left = 62.0, right = max(Double(width) - 214, left + 60)
        let ratio = (Double(minute) - first) / (last - first)
        return CGFloat(left + (right - left) * min(max(ratio, -0.02), 1.06))
    }

    /// 名前を書ける幅。次の駅の名前と重ならないようにする。
    private func room(after index: Int, _ width: CGFloat) -> CGFloat {
        let here = at(stops[index].start, width)
        let next = index + 1 < stops.count ? at(stops[index + 1].start, width) - here : 120
        let before = index > 0 ? here - at(stops[index - 1].start, width) : 120
        return max(min(next, before, 130) - 6, 24)
    }
}
