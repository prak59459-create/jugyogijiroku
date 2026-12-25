import SwiftUI

/// デザインの数字で書く時計。変わった数字だけを書き直す。
struct ArtDigits: View {
    var text: String
    /// 数字 1 つの大きさ
    var size = CGSize(width: 74, height: 128)
    /// 「:」の幅
    var colon: CGFloat = 46
    var spacing: CGFloat = 2

    var body: some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                ArtDigit(letter: String(item.element), size: size, colon: colon)
            }
        }
    }
}

private struct ArtDigit: View {
    var letter: String
    var size: CGSize
    var colon: CGFloat
    @State private var turn = 0

    var body: some View {
        let isColon = letter == ":"
        ArtView(isColon ? "digit.colon" : "digit." + letter, turn: turn)
            .frame(width: isColon ? colon : size.width, height: size.height)
            .onChange(of: letter) { turn += 1 }
    }
}

/// 録音中の印と、その字
struct ArtLamp: View {
    var text: String
    var isRunning: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRunning { ArtView("recDot").frame(width: 38, height: 38) }
            Text(text).font(Look.shared.font(22, relativeTo: .title3)).foregroundStyle(isRunning ? Paper.record : Paper.faint)
        }
    }
}

/// 何時間目かの数字。止まった絵で書く。
struct ArtNumber: View {
    var number: Int?
    var height: CGFloat = 42

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(String(number ?? 0).enumerated()), id: \.offset) { item in
                if number == nil { Text("–").font(Look.shared.font(28)) } else { ArtImage("digit.\(item.element)") }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(number.map { "\($0)時間目" } ?? "時間外")
    }
}

/// 議事録の見出しの色。字から選ぶので、いつも同じ色になる。
enum HeadingColor {
    static func name(_ text: String) -> String {
        let kinds: [(name: String, words: [String])] = [
            ("red", ["テスト", "試験"]), ("blue", ["宿題", "課題", "持ち物"]), ("green", ["質", "問", "疑"]),
            ("purple", ["補足", "背景"]), ("pink", ["用語", "単語", "公式", "文法", "表現"]), ("yellow", ["要点", "まとめ", "大事", "ポイント"]),
        ]
        return kinds.first { kind in kind.words.contains { text.contains($0) } }?.name ?? "orange"
    }
}
