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

struct SubjectLabel: View {
    var subject: String
    @Environment(AppModel.self) private var model

    private static let colors: [Color] = [.red, .blue, .green, .orange, .purple, .teal, .brown, .pink, .indigo, .mint]

    private var color: Color { SubjectLabel.color(of: subject, in: model.settings.subjects) }

    static func color(of subject: String, in subjects: [String]) -> Color {
        guard let index = subjects.firstIndex(of: subject) else { return .gray }
        return colors[index % colors.count]
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(subject)
        }
    }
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
            // 文字が大きくて横に並ばない時は、縦に並べる
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { actions }
                VStack(alignment: .leading, spacing: 12) { actions }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Paper.card, in: .rect(cornerRadius: 14))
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
