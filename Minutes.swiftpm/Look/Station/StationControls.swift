import SwiftUI

/// 一覧の見出し。小さな案内の看板。
struct StationCaption: View {
    var text: String

    var body: some View {
        HStack(spacing: 7) {
            Text(text).font(Look.shared.font(15, relativeTo: .subheadline))
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8)).foregroundStyle(Paper.named("sign"))
        }
        .foregroundStyle(Paper.named("onPlate"))
        .padding(.horizontal, 11).padding(.vertical, 5)
        .background { RoundedRectangle(cornerRadius: 4).fill(Paper.named("plate")).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.18), lineWidth: 1) } }
        .padding(.bottom, 4)
    }
}

/// 一覧の 1 行。選んだ行の左に、路線の色。
struct StationRow: View {
    var isSelected: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            if isSelected {
                Paper.named("line").opacity(Look.shared.isNight ? 0.34 : 0.16)
                    .overlay(alignment: .leading) { Paper.named("line").frame(width: 7) }
            }
            Paper.rule.frame(height: 1).padding(.horizontal, 16)
        }
    }
}

/// スイッチ。入れると、電車が右の駅へ動く。
struct StationSwitch: View {
    var isOn: Bool

    var body: some View {
        let back: Color = isOn ? Paper.named("line") : Paper.named("steelDark")
        Capsule().fill(back)
            .overlay { Capsule().strokeBorder(Color.black.opacity(0.22), lineWidth: 1.5) }
            .overlay { Capsule().fill(Color.white.opacity(0.85)).frame(height: 2.5).padding(.horizontal, 10).offset(y: 8.5) }
            .overlay(alignment: isOn ? .trailing : .leading) { ArtImage("train").frame(width: 42, height: 16.5).padding(.horizontal, 5).offset(y: 1) }
    }
}

/// 再生の線。聞いた所まで、線路に色が付く。
struct StationSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, train: CGFloat = isHeld ? 66 : 56
        ZStack(alignment: .leading) {
            StationTrackLine(ratio: ratio)
            ArtImage("train").frame(width: train, height: train * 52 / 132).offset(x: here - train / 2, y: -train * 0.18)
        }
        .animation(.spring(duration: 0.2), value: isHeld)
    }
}

/// 進んだ所まで色の付いた線路。両端に駅。
struct StationTrackLine: View {
    var ratio: Double
    var isGrowing = true

    var body: some View {
        GeometryReader { place in
            let here = place.size.width * min(max(ratio, 0), 1), y = place.size.height / 2
            Capsule().fill(Paper.named("steel").opacity(0.55)).frame(height: 7).position(x: place.size.width / 2, y: y)
            Paper.named("line").frame(width: max(here, 0.1), height: 7).position(x: here / 2, y: y)
            StationDot(size: 13).position(x: 0, y: y)
            StationDot(size: 13).position(x: place.size.width, y: y)
        }
        .frame(height: 14)
    }
}

/// 進み具合。電車が、終点まで走る。
struct StationProgress: View {
    var ratio: Double

    var body: some View {
        StationTrackLine(ratio: ratio)
            .overlay {
                GeometryReader { place in
                    ArtImage("train").frame(width: 52, height: 20.5)
                        .position(x: place.size.width * min(max(ratio, 0), 1), y: -2.5)
                }
            }
            .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 2)
    }
}

/// 続けて録った日数。発車標の下の、小さな案内。
struct StationStreak: View {
    var days: Int

    var body: some View {
        HStack(spacing: 5) {
            LookIcon("flame.fill", color: Paper.named("led"))
            Text("連続").foregroundStyle(Paper.named("onPlate"))
            Text("\(days)日").foregroundStyle(Paper.named("led"))
        }
        .font(Look.shared.dots(17))
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background { StationLED() }
        .contentShape(.rect)
    }
}
