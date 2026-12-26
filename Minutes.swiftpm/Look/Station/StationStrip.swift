import MinutesArt
import SwiftUI

/// 上の路線図の、駅 1 つの場所
struct StationStop {
    var isSelected: Bool
    var place: Anchor<CGRect>
}

struct StationStopKey: PreferenceKey {
    static var defaultValue: [StationStop] { [] }

    static func reduce(value: inout [StationStop], nextValue: () -> [StationStop]) { value += nextValue() }
}

/// 路線図の、駅の名前。ページを選ぶ札。
struct StationTab: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    var body: some View {
        HStack(spacing: 7) {
            if showsIcon { picture.frame(width: 26, height: 26) }
            Text(title).font(Look.shared.font(18)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .padding(.horizontal, 20)
        .frame(minWidth: 142, minHeight: 32)
        // 下に、線路と駅を描く所を空ける
        .padding(.bottom, 27)
        .contentShape(.rect)
        .anchorPreference(key: StationStopKey.self, value: .bounds) { [StationStop(isSelected: isSelected, place: $0)] }
    }

    @ViewBuilder private var picture: some View {
        if isSelected { Paper.accent.mask { ArtImage(stencil: "icon." + icon) } } else { ArtImage("icon." + icon) }
    }
}

/// 駅の名前を並べる台。下に路線を引き、選んだ駅へ電車が走る。
struct StationShelf<Content: View>: View {
    var content: Content

    var body: some View {
        content
            .padding(.top, 2)
            .frame(maxWidth: .infinity)
            .overlayPreferenceValue(StationStopKey.self) { stops in
                GeometryReader { place in
                    StationRail(stops: stops.map { stop in StationRail.Stop(x: place[stop.place].midX, bottom: place[stop.place].maxY, isSelected: stop.isSelected) }, size: place.size)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background { Paper.card.shadow(color: .black.opacity(0.14), radius: 5, y: 2).ignoresSafeArea(edges: .top) }
            .zIndex(1)
    }
}

/// 路線と、駅と、電車
private struct StationRail: View {
    struct Stop: Equatable {
        var x: CGFloat
        var bottom: CGFloat
        var isSelected: Bool
    }

    var stops: [Stop]
    var size: CGSize
    @State private var isBack = false

    var body: some View {
        let here = stops.firstIndex { $0.isSelected } ?? 0
        // 名前が 2 行に分かれた時は、線を引かない
        if let first = stops.first, stops.allSatisfy({ abs($0.bottom - first.bottom) < 2 }) {
            let y = size.height - 12
            ZStack(alignment: .topLeading) {
                Paper.named("line").frame(width: size.width, height: 7).position(x: size.width / 2, y: y)
                ForEach(stops.indices, id: \.self) { index in
                    StationDot(color: Paper.named(index == here ? "sign" : "faceW")).position(x: stops[index].x, y: y)
                }
                train.position(x: stops[here].x, y: y - 10)
                    .animation(Look.shared.moves ? .smooth(duration: 0.62) : nil, value: stops[here].x)
            }
            .onChange(of: here) { old, new in isBack = new < old }
        }
    }

    private var train: some View {
        ArtImage("train").frame(width: 53, height: 20.9).scaleEffect(x: isBack ? -1 : 1)
    }
}
