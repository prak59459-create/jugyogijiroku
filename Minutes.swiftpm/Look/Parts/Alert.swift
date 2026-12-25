import SwiftUI

/// 授業中でも気付くように、大きく出す注意。録音の画面で使う。
public struct LookAlert: View {
    var text: String
    var icon: String
    /// 色の名前
    var color: String

    public init(_ text: String, icon: String, color: String) {
        self.text = text
        self.icon = icon
        self.color = color
    }

    public var body: some View {
        switch Look.shared.design {
        case .board:
            label(LookIcon(icon, color: Paper.named(color)))
                .background { Paper.named(color).opacity(0.2).mask { Grain(name: "chalk-light") } }
                .chalkBox(Paper.named(color), width: 2.6, seed: 61)
        case .note:
            // 紙のテープに書いて、貼る
            label(LookIcon(icon))
                .background {
                    WashiTape(color: Paper.named(color == "record" ? "hlP" : "hlO"), pattern: .plain)
                        .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1.5)
                }
                .rotationEffect(.degrees(-0.35))
        case .station:
            // 運行情報の、光る案内板
            let light: Color = Paper.named(color == "record" ? "ledRed" : "led")
            Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { LookIcon(icon, color: light) }
                .font(Look.shared.dots(19, relativeTo: .headline)).foregroundStyle(light)
                .padding(.horizontal, 16).padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { StationLED(radius: 7).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Paper.named("steelDark"), lineWidth: 2) } }
        case .stars:
            label(LookIcon(icon, color: Paper.named(color)))
                .background {
                    Notched(notch: 10).fill(Paper.card).overlay { Notched(notch: 10).fill(Paper.named(color).opacity(0.16)) }
                        .overlay { Notched(notch: 10).stroke(Paper.named(color), lineWidth: 2) }
                }
        case .tape: TapeAlert(text: text, icon: icon, color: color)
        case .ink: InkAlert(text: text, icon: icon, color: color)
        default:
            label(LookIcon(icon, color: Paper.named(color))).background(Paper.named(color).opacity(0.15), in: .rect(cornerRadius: 14))
        }
    }

    private func label(_ picture: LookIcon) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { picture }
            .font(Look.shared.font(18, relativeTo: .headline))
            .foregroundStyle(Paper.ink)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
