import MinutesArt
import SwiftUI

/// 一覧の 1 行。選んだ行は、左の端に、しまが立つ。
struct TapeRow: View {
    var isSelected: Bool

    var body: some View {
        if isSelected {
            Paper.named("stripeC").opacity(Look.shared.isNight ? 0.2 : 0.36)
                .overlay(alignment: .leading) {
                    HStack(spacing: 0) {
                        Paper.named("stripeA").frame(width: 3.5)
                        Paper.named("stripeB").frame(width: 3.5)
                        Paper.named("stripeC").frame(width: 3.5)
                    }
                }
        } else {
            Paper.rule.frame(height: 1).padding(.horizontal, 14)
        }
    }
}

/// 字を打つ所。罫線の入った、カセットのラベル。
struct TapeField: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        shape.fill(Paper.card.shadow(.inner(color: .black.opacity(0.2), radius: 2.5, y: 2)))
            .overlay(alignment: .bottom) { Paper.named("stripeB").frame(height: 2).padding(.horizontal, 12).padding(.bottom, 5).opacity(0.8) }
            .overlay { shape.strokeBorder(Paper.named("plasticEdge"), lineWidth: 1.2) }
    }
}

/// 横に動かすスイッチ。入れると、後ろにしまが出る。
struct TapeSwitch: View {
    var isOn: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            KeySlot(radius: 7)
            TapeStripes(thick: 7.4).clipShape(.rect(cornerRadius: 4)).padding(5).opacity(isOn ? 1 : 0)
            KeyCap(radius: 5, depth: 3).overlay { ridges.padding(.bottom, 3) }
                .frame(width: 28, height: 30)
                .offset(x: isOn ? 28 : 2)
        }
    }

    /// 指がすべらないための、3 本のすじ
    private var ridges: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in Capsule().fill(Paper.named("plasticEdge")).frame(width: 1.8, height: 13) }
        }
    }
}

/// 再生の位置。目盛りの付いたみぞの上を、音量のつまみが動く。
struct TapeSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, tall: CGFloat = isHeld ? 46 : 41
        ZStack(alignment: .leading) {
            FaderTicks().stroke(Paper.faint.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, lineCap: .butt)).frame(height: 34)
            KeySlot(radius: 4).frame(height: 8)
            TapeStripes(thick: 1.7).clipShape(.rect(cornerRadius: 2)).frame(width: max(here - 1, 0.1)).padding(.leading, 1.5)
            ArtImage("knob.fader").frame(width: tall * 30 / 46, height: tall).offset(x: here - tall * 15 / 46)
        }
        .animation(.spring(duration: 0.22), value: isHeld)
    }
}

/// みぞの上と下の目盛り
private struct FaderTicks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 0...20 {
            let x = rect.minX + rect.width * CGFloat(index) / 20, length: CGFloat = index % 5 == 0 ? 8 : 4.5
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.minY + length))
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY - length))
        }
        return path
    }
}

/// 進み具合。左のリールから右のリールへ、テープが移っていく。
struct TapeProgress: View {
    var ratio: Double

    var body: some View {
        let done = min(max(ratio, 0), 1)
        HStack(spacing: 7) {
            reel(1 - done)
            GeometryReader { place in
                ZStack(alignment: .leading) {
                    KeySlot(radius: 4)
                    TapeStripes(thick: 2.4).clipShape(.rect(cornerRadius: 2)).padding(1.8).frame(width: max(place.size.width * done, 0.1), alignment: .leading)
                }
            }
            .frame(height: 11)
            reel(done)
        }
        .frame(height: 32)
    }

    /// 巻いたテープの太さは、本物と同じ計算
    private func reel(_ share: Double) -> some View {
        let wide = 2 * CGFloat(Reel.radius(share)) / 60 * 16
        return ZStack {
            Circle().fill(Paper.named("tapeB")).overlay { Circle().strokeBorder(Paper.named("tapeA"), lineWidth: 1) }.frame(width: wide, height: wide)
            ArtImage("hub").frame(width: 13, height: 13).rotationEffect(.degrees(-ratio * 1440))
        }
        .frame(width: 32, height: 32)
    }
}

/// 続けて録った日数。1 日に 1 つ、ランプがともる。
struct TapeStreak: View {
    var days: Int

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 2.5) {
                ForEach(0..<14, id: \.self) { index in lamp(index) }
            }
            Text("\(days)日続けて録音").font(Look.shared.pop(15)).foregroundStyle(Paper.named("dial"))
        }
        .lineLimit(1)
        .padding(.horizontal, 12).frame(minHeight: 36)
        .background { KeySlot(radius: 7) }
        .contentShape(.rect)
    }

    private func lamp(_ index: Int) -> some View {
        // 14 日ごとに、初めの色へ戻る
        let count = days == 0 ? 0 : (days - 1) % 14 + 1, isOn = index < count, name = index > 11 ? "record" : index > 8 ? "stripeC" : "stripeB"
        let light: Color = Paper.named(name), off: Color = Paper.named("deckLight")
        return RoundedRectangle(cornerRadius: 1.5).fill(isOn ? light : off.opacity(0.6)).frame(width: 6.5, height: 16)
            .shadow(color: light.opacity(isOn ? 0.7 : 0), radius: 3)
    }
}

/// 授業中でも気付くように、大きく出す注意。黒い表示の中で、ランプが光る。
struct TapeAlert: View {
    var text: String
    var icon: String
    /// 色の名前
    var color: String

    var body: some View {
        let light: Color = color == "record" ? Color(red: 1, green: 0.42, blue: 0.33) : Paper.named("lampOn")
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { LookIcon(icon, color: light) }
            .font(Look.shared.pop(17, relativeTo: .headline)).foregroundStyle(light)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                KeySlot(radius: 9)
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(light.opacity(0.9), lineWidth: 1.6) }
                    .shadow(color: light.opacity(0.4), radius: 7)
            }
    }
}
