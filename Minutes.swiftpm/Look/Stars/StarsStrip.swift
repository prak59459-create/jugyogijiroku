import MinutesArt
import SwiftUI

/// 上の星座の、星 1 つの場所
struct StarsNode {
    var isSelected: Bool
    var place: Anchor<CGRect>
}

struct StarsNodeKey: PreferenceKey {
    static var defaultValue: [StarsNode] { [] }

    static func reduce(value: inout [StarsNode], nextValue: () -> [StarsNode]) { value += nextValue() }
}

/// ページを選ぶ札。下に、星座の星が 1 つずつ付く。
struct StarsTab: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showsIcon { ArtImage("icon." + icon).frame(width: 28, height: 28) }
            Text(title).font(Look.shared.font(19)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .scaleEffect(isSelected ? 1.06 : 1)
        .animation(Look.shared.moves ? .spring(duration: 0.4, bounce: 0.35) : nil, value: isSelected)
        .offset(y: StarsLift.of(icon) * 0.5)
        .padding(.horizontal, 18)
        .frame(minWidth: 146, minHeight: 34)
        // 下に、星と線を描く所を空ける
        .padding(.top, 4).padding(.bottom, 25)
        .contentShape(.rect)
        .anchorPreference(key: StarsNodeKey.self, value: .bounds) { [StarsNode(isSelected: isSelected, place: $0)] }
    }
}

/// 札を並べる台。5 つの星がつながって、1 つの星座になる。
struct StarsShelf<Content: View>: View {
    var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .backgroundPreferenceValue(StarsNodeKey.self) { nodes in
                GeometryReader { place in
                    let points: [CGPoint] = nodes.enumerated().map { item in
                        let box = place[item.element.place]
                        return CGPoint(x: box.midX, y: box.maxY - 14 + StarsLift.all[item.offset % 5])
                    }
                    StarsChart(points: points, here: nodes.firstIndex { $0.isSelected } ?? 0, width: place.size.width)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// 星の高さのずれ
private enum StarsLift {
    static let all: [CGFloat] = [1, -6, 4, -4, 3]

    static func of(_ icon: String) -> CGFloat {
        let names = ["today", "minutes", "study", "homework", "settings"]
        return names.firstIndex(of: icon).map { all[$0] } ?? 0
    }
}

/// 線でつないだ星と、線の上を走る光
private struct StarsChart: View {
    var points: [CGPoint]
    /// 選んだ星
    var here: Int
    var width: CGFloat
    /// 光の頭と尾。尾は、少し遅れて付いてくる。
    @State private var head = 0.0
    @State private var tail = 0.0
    @State private var isReady = false

    var body: some View {
        // 名前が 2 行に分かれた時は、線を引かない
        if points.count > 1, points.allSatisfy({ abs($0.y - points[0].y) < 16 }) {
            let ends = [CGPoint(x: -16, y: points[0].y + 6)] + points + [CGPoint(x: width + 16, y: points[points.count - 1].y - 5)]
            let place = isReady ? head : Double(here), back = isReady ? tail : Double(here)
            let dot: Color = Look.shared.isNight ? Paper.named("star") : Paper.ink
            ZStack(alignment: .topLeading) {
                StarsThread.chain(ends, gap: 8).stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                ForEach(points.indices, id: \.self) { index in
                    Circle().fill(dot).frame(width: StarsChart.sizes[index % 5], height: StarsChart.sizes[index % 5]).position(points[index])
                }
                ChartRun(points: points, from: back, to: place).stroke(Paper.named("spot"), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                ChartSpot(points: points, place: place, size: 19).fill(Paper.named("spot").opacity(0.2))
                ChartStar(points: points, place: place, size: 16).fill(Paper.named("spot"))
                ChartSpot(points: points, place: place, size: 3.6).fill(Paper.card)
            }
            .onAppear {
                head = Double(here)
                tail = Double(here)
                isReady = true
            }
            .onChange(of: here) {
                let moves = Look.shared.moves
                withAnimation(moves ? .smooth(duration: 0.42) : nil) { head = Double(here) }
                withAnimation(moves ? .smooth(duration: 0.8) : nil) { tail = Double(here) }
            }
        }
    }

    private static let sizes: [CGFloat] = [8, 7, 8.5, 6.5, 7.5]

    /// 星の並びの、place 番目の所。1.5 なら、2 つ目と 3 つ目の間。
    static func point(_ points: [CGPoint], _ place: Double) -> CGPoint {
        let safe = min(max(place, 0), Double(points.count - 1)), index = min(Int(safe), points.count - 2), rest = safe - Double(index)
        let from = points[index], to = points[index + 1]
        return CGPoint(x: from.x + (to.x - from.x) * rest, y: from.y + (to.y - from.y) * rest)
    }
}

/// 光の通り道
private struct ChartRun: Shape {
    var points: [CGPoint]
    var from: Double
    var to: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1, abs(to - from) > 0.01 else { return path }
        path.move(to: StarsChart.point(points, from))
        let low = min(from, to), high = max(from, to)
        let between = points.indices.filter { Double($0) > low && Double($0) < high }
        let order: [Int] = from < to ? between : between.reversed()
        for index in order { path.addLine(to: points[index]) }
        path.addLine(to: StarsChart.point(points, to))
        return path
    }
}

private struct ChartStar: Shape {
    var points: [CGPoint]
    var place: Double
    var size: CGFloat

    var animatableData: Double {
        get { place }
        set { place = newValue }
    }

    func path(in rect: CGRect) -> Path { Glint.path(StarsChart.point(points, place), size, 0.12) }
}

private struct ChartSpot: Shape {
    var points: [CGPoint]
    var place: Double
    var size: CGFloat

    var animatableData: Double {
        get { place }
        set { place = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = StarsChart.point(points, place)
        return Path(ellipseIn: CGRect(x: center.x - size, y: center.y - size, width: size * 2, height: size * 2))
    }
}
