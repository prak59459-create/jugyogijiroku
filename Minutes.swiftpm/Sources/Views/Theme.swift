import SwiftUI
import UIKit

/// ノート風の見た目に使う色
enum Paper {
    static let page = color(0xFBFAF5, dark: 0x1A1B1E)
    static let card = color(0xFFFFFF, dark: 0x26282C)
    static let rule = color(0xCFE0EE, dark: 0x2E3A46)
    static let margin = color(0xE9A8A2, dark: 0x7A4343)
    static let ink = color(0x2A2D31, dark: 0xE6E4DE)
    /// 自分で書いた文
    static let pen = color(0x1F4E9E, dark: 0x9BBCF5)
    /// 授業で話されていない補足
    static let supplement = color(0xFFF3D1, dark: 0x3A3322)

    private static func color(_ light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        })
    }
}

extension NoteTextSize {
    /// ふつうの時は、iPad の設定の文字の大きさのまま
    var range: ClosedRange<DynamicTypeSize> {
        switch self {
        case .small: DynamicTypeSize.small...DynamicTypeSize.small
        case .standard: DynamicTypeSize.xSmall...DynamicTypeSize.accessibility5
        case .large: DynamicTypeSize.xLarge...DynamicTypeSize.xLarge
        case .larger: DynamicTypeSize.xxLarge...DynamicTypeSize.xxLarge
        case .largest: DynamicTypeSize.xxxLarge...DynamicTypeSize.xxxLarge
        }
    }
}

extension Mark.Kind {
    /// 白い文字を載せても読める濃さの色
    var color: Color {
        switch self {
        case .important: Color(red: 0.70, green: 0.33, blue: 0.04)
        case .exam: Color(red: 0.73, green: 0.11, blue: 0.11)
        case .homework: Color(red: 0.11, green: 0.31, blue: 0.85)
        case .unclear: Color(red: 0.49, green: 0.13, blue: 0.81)
        }
    }
}

/// 科目に付けられる色
struct SubjectColor: Identifiable {
    var id: String
    var label: String
    var color: Color

    /// 並びの順に使う。名前は設定に残るので変えない。
    static let all: [SubjectColor] = [
        SubjectColor(id: "red", label: "赤", color: .red),
        SubjectColor(id: "blue", label: "青", color: .blue),
        SubjectColor(id: "green", label: "緑", color: .green),
        SubjectColor(id: "orange", label: "オレンジ", color: .orange),
        SubjectColor(id: "purple", label: "紫", color: .purple),
        SubjectColor(id: "teal", label: "青緑", color: .teal),
        SubjectColor(id: "brown", label: "茶", color: .brown),
        SubjectColor(id: "pink", label: "ピンク", color: .pink),
        SubjectColor(id: "indigo", label: "あい色", color: .indigo),
        SubjectColor(id: "mint", label: "ミント", color: .mint),
    ]
}

/// 科目に付けられるアイコン
struct SubjectIcon: Identifiable {
    /// SF Symbols の名前
    var id: String
    var label: String

    static let all: [SubjectIcon] = [
        SubjectIcon(id: "character.book.closed.ja", label: "本（国語）"),
        SubjectIcon(id: "scroll", label: "巻物（古典）"),
        SubjectIcon(id: "function", label: "関数（数学）"),
        SubjectIcon(id: "ruler", label: "定規"),
        SubjectIcon(id: "flask", label: "フラスコ（理科）"),
        SubjectIcon(id: "atom", label: "原子（物理）"),
        SubjectIcon(id: "leaf", label: "葉（生物）"),
        SubjectIcon(id: "globe.asia.australia", label: "地球（社会）"),
        SubjectIcon(id: "building.columns", label: "建物（歴史）"),
        SubjectIcon(id: "textformat.abc", label: "ABC（英語）"),
        SubjectIcon(id: "desktopcomputer", label: "パソコン（情報）"),
        SubjectIcon(id: "chevron.left.forwardslash.chevron.right", label: "プログラム"),
        SubjectIcon(id: "hammer", label: "かなづち（技術）"),
        SubjectIcon(id: "music.note", label: "音符（音楽）"),
        SubjectIcon(id: "paintpalette", label: "パレット（美術）"),
        SubjectIcon(id: "figure.run", label: "走る人（体育）"),
        SubjectIcon(id: "fork.knife", label: "食事（家庭科）"),
        SubjectIcon(id: "star", label: "星"),
    ]

    /// 科目の名前から決める
    static func guess(_ subject: String) -> String? {
        let words: [(String, String)] = [
            ("古典", "scroll"), ("古文", "scroll"), ("漢文", "scroll"), ("国語", "character.book.closed.ja"), ("現代文", "character.book.closed.ja"),
            ("数学", "function"), ("物理", "atom"), ("生物", "leaf"), ("理科", "flask"), ("化学", "flask"), ("地学", "flask"),
            ("歴史", "building.columns"), ("日本史", "building.columns"), ("世界史", "building.columns"),
            ("社会", "globe.asia.australia"), ("地理", "globe.asia.australia"), ("公民", "globe.asia.australia"), ("公共", "globe.asia.australia"),
            ("英", "textformat.abc"), ("情報", "desktopcomputer"), ("技術", "hammer"), ("音楽", "music.note"), ("美術", "paintpalette"),
            ("体育", "figure.run"), ("保健", "figure.run"), ("家庭", "fork.knife"),
        ]
        return words.first { subject.contains($0.0) }?.1
    }
}

struct SubjectLabel: View {
    var subject: String
    @Environment(AppModel.self) private var model

    static func color(of subject: String, in templates: [SubjectTemplate]) -> Color {
        guard let index = templates.firstIndex(where: { $0.subject == subject }) else { return .gray }
        if let name = templates[index].color, let found = SubjectColor.all.first(where: { $0.id == name }) { return found.color }
        return SubjectColor.all[index % SubjectColor.all.count].color
    }

    static func icon(of subject: String, in templates: [SubjectTemplate]) -> String? {
        if let icon = templates.first(where: { $0.subject == subject })?.icon { return icon.isEmpty ? nil : icon }
        return SubjectIcon.guess(subject)
    }

    var body: some View {
        let color = SubjectLabel.color(of: subject, in: model.settings.templates)
        HStack(spacing: 6) {
            if let icon = SubjectLabel.icon(of: subject, in: model.settings.templates) {
                Image(systemName: icon).foregroundStyle(color).imageScale(.small).accessibilityHidden(true)
            } else {
                Circle().fill(color).frame(width: 10, height: 10)
            }
            Text(subject)
        }
    }
}

/// 録音の時刻。触ると、そこから再生する。小さい字でも押しやすいように、押せる所を上下に広げる。見た目の高さは変えない。
struct TimeButton: View {
    var time: Double
    var play: () -> Void

    var body: some View {
        Button(action: play) {
            Text(Clock.text(time)).monospacedDigit().padding(.vertical, 7).frame(minWidth: 44, alignment: .trailing).contentShape(.rect)
        }
        .padding(.vertical, -7)
        .accessibilityLabel("\(Clock.text(time)) から再生")
    }
}

private struct LineCap: ViewModifier {
    var count: Int
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View { content.lineLimit(size.isAccessibilitySize ? nil : count) }
}

extension View {
    /// 行の数を抑える。文字を大きくしている時は、文が途中で切れないように、抑えない。
    func lineCap(_ count: Int) -> some View { modifier(LineCap(count: count)) }
}

/// 知らせと、それに対する操作
struct Notice<Actions: View>: View {
    var icon: String
    var title: String
    var message = ""
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.headline)
            if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(.secondary) }
            WrapLayout { actions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Paper.card, in: .rect(cornerRadius: 14))
    }
}

/// 横に並べ、入りきらない分は次の行に送る。
/// ViewThatFits と違って、文字の大きさが変わっても部品を作り直さないので、VoiceOver で選んでいる所が飛ばない。
struct WrapLayout: Layout {
    var spacing: CGFloat = 12
    /// 行の間。決めなければ、横の間と同じ。
    var lineSpacing: CGFloat?
    var isCentered = false

    private struct Row {
        var items: [(index: Int, size: CGSize)]
        var size: CGSize
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let all = rows(of: subviews, width: proposal.width ?? .infinity)
        let gaps = (lineSpacing ?? spacing) * CGFloat(max(all.count - 1, 0))
        return CGSize(width: all.map(\.size.width).max() ?? 0, height: all.reduce(gaps) { $0 + $1.size.height })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(of: subviews, width: bounds.width) {
            var x = bounds.minX + (isCentered ? (bounds.width - row.size.width) / 2 : 0)
            for item in row.items {
                let place = CGPoint(x: x, y: y + (row.size.height - item.size.height) / 2)
                subviews[item.index].place(at: place, proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.size.height + (lineSpacing ?? spacing)
        }
    }

    private func rows(of subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            // 測った時と置く時の、計算の端数の違いで折り返さないようにする
            if let last = rows.last, last.size.width + spacing + size.width <= width + 0.5 {
                rows[rows.count - 1].items.append((index, size))
                rows[rows.count - 1].size = CGSize(width: last.size.width + spacing + size.width, height: max(last.size.height, size.height))
            } else {
                rows.append(Row(items: [(index, size)], size: size))
            }
        }
        return rows
    }
}

/// 文字起こしや議事録づくりの進み具合
struct ActivityLabel: View {
    var activity: Processor.Activity

    var body: some View {
        if let ratio = activity.ratio {
            ProgressView(value: ratio) { label }
        } else {
            HStack(spacing: 10) {
                ProgressView()
                label
            }
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            Text(activity.label)
            if let left = activity.left { Text(left).foregroundStyle(.secondary) }
        }
        .font(.subheadline)
    }
}

/// 失敗した後に、次にすることのボタン
struct StepButton: View {
    var step: NextStep
    /// 失敗した授業
    var id: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        if step == .engine, let id {
            WriteMenu(id: id, title: step.label).menuStyle(.button)
        } else if step == .check, let id {
            SendCheckButton(id: id, title: step.label)
        } else if step == .folder {
            FolderButton(title: step.label)
        } else {
            Button(step.label) { model.take(step, for: id) }
        }
    }
}

/// 失敗した授業の、次にすることと、もう一度
struct FailureButtons: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if let lesson = model.lessons.lessons[id], lesson.failure != nil {
            if let step = lesson.step, step != .again { StepButton(step: step, id: id).buttonStyle(.borderedProminent) }
            if lesson.step != .forgive { StepButton(step: .again, id: id).buttonStyle(.bordered) }
        }
    }
}
