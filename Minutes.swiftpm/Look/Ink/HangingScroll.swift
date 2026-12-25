import SwiftUI

/// 掛け軸。今月の絵に、今日の日付を書く。さわると巻き上がり、次の月の絵に掛けかわる。
struct HangingScroll: View {
    var day: TodayDay
    /// 掛けかえた月。今月なら nil。
    @State private var other: Int?
    /// 下までどれだけ開いているか
    @State private var open: CGFloat = 1
    @State private var isTurning = false
    /// ゆれるたびに増やす
    @State private var swings = 0

    /// 布の幅と、上の棒から下の棒までの長さ
    private static let sheet = CGSize(width: 276, height: 527)

    var body: some View {
        let long = HangingScroll.sheet.height * open
        ZStack(alignment: .top) {
            // 壁にうつる影
            RoundedRectangle(cornerRadius: 3).fill(.black.opacity(Look.shared.isNight ? 0.5 : 0.22)).frame(width: 270, height: max(long, 1)).blur(radius: 8).offset(x: 5, y: 54)
            ScrollSheet(month: other ?? day.month, day: other == nil ? day : nil)
                .frame(width: HangingScroll.sheet.width, height: HangingScroll.sheet.height)
                .frame(height: max(long, 1), alignment: .top).clipped()
                .offset(y: 46)
            ArtImage("mount.cord").frame(width: 150, height: 47).offset(y: 2)
            ScrollRod(width: 284, height: 8).offset(y: 42)
            // 巻いた分だけ、下の棒が太くなる
            ScrollRod(width: 282, height: 17 + 15 * (1 - open), hasKnobs: true).offset(y: 44 + long)
        }
        .frame(width: 300, height: 598, alignment: .top)
        .keyframeAnimator(initialValue: 0.0, trigger: swings) { view, angle in
            view.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 0.02))
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(0.9, duration: 0.3)
                CubicKeyframe(-0.7, duration: 0.5)
                CubicKeyframe(0.4, duration: 0.5)
                CubicKeyframe(-0.2, duration: 0.5)
                CubicKeyframe(0, duration: 0.5)
            }
        }
        .contentShape(.rect)
        .onTapGesture { change() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.label)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityAction(named: "次の月の絵にかえる") { change() }
    }

    private func change() {
        guard !isTurning else { return }
        let next = (other ?? day.month) % 12 + 1, month: Int? = next == day.month ? nil : next
        guard Look.shared.moves else {
            other = month
            return
        }
        isTurning = true
        withAnimation(.easeIn(duration: 0.55)) { open = 0.01 } completion: {
            other = month
            swings += 1
            withAnimation(.spring(duration: 0.85, bounce: 0.12)) { open = 1 } completion: { isTurning = false }
        }
    }
}

/// 布に貼った絵。上から、無地の布、金らん、絵、金らん、無地の布。
private struct ScrollSheet: View {
    var month: Int
    /// 今月の絵なら、今日の日付
    var day: TodayDay?

    var body: some View {
        VStack(spacing: 0) {
            Paper.named("clothDark").frame(height: 68).overlay { ribbons }
            VStack(spacing: 0) {
                ScrollCloth(name: "tile.band", unit: 12).frame(height: 14)
                painting
                ScrollCloth(name: "tile.band", unit: 12).frame(height: 9)
            }
            .frame(width: 236)
            .padding(.vertical, 6.4)
            .frame(maxWidth: .infinity)
            .background { ScrollCloth(name: "tile.cloth", unit: 20) }
            Paper.named("clothDark").frame(maxHeight: .infinity)
        }
    }

    private var painting: some View {
        ArtView("month." + String(month)).frame(width: 236, height: 381.2)
            .background(Paper.card)
            .overlay(alignment: .topTrailing) { words.padding(.top, 15).padding(.trailing, 11) }
            .clipped()
            .shadow(color: .black.opacity(0.35), radius: 1.5)
    }

    @ViewBuilder private var words: some View {
        if let day {
            HStack(alignment: .top, spacing: 3) {
                InkVertical(day.weekday + "曜日", size: 14.5, spacing: 0).foregroundStyle(Paper.accent).padding(.top, 24)
                InkVertical(kanji(day.month) + "月" + kanji(day.day) + "日", size: 23.5, spacing: 0.02).foregroundStyle(Paper.ink)
            }
            .dynamicTypeSize(.large)
        } else {
            HStack(alignment: .top, spacing: 3) {
                InkVertical(kanji(month) + "月", size: 14.5, spacing: 0).foregroundStyle(Paper.accent).padding(.top, 24)
                InkVertical(Season.month(month), size: 27, spacing: 0.04).foregroundStyle(Paper.ink)
            }
            .dynamicTypeSize(.large)
        }
    }

    /// 上から下がる、2 本の細い布
    private var ribbons: some View {
        HStack {
            ribbon
            Spacer()
            ribbon
        }
        .padding(.horizontal, 62)
    }

    private var ribbon: some View {
        Paper.named("cloth").frame(width: 12)
            .overlay(alignment: .leading) { Color.white.opacity(0.14).frame(width: 1) }
            .shadow(color: .black.opacity(0.25), radius: 1, x: 1)
    }
}

/// 模様の布。unit は、模様 1 つの幅。
struct ScrollCloth: View {
    var name: String
    var unit: CGFloat

    var body: some View {
        let look = Look.shared
        if let art = ArtShelf.art(name, look.design), let image = ArtShelf.image(name, look.palette, scale: Double(unit) * 3 / art.size[0]) {
            Image(decorative: image, scale: 3).resizable(resizingMode: .tile)
        } else {
            Paper.named("cloth")
        }
    }
}

/// 掛け軸の、木の棒。下の棒には、白いつまみが付く。
struct ScrollRod: View {
    var width: CGFloat
    var height: CGFloat
    var hasKnobs = false

    var body: some View {
        let wood = LinearGradient(colors: [Paper.named("rodLight"), Paper.named("rod"), Paper.named("rodDark")], startPoint: .top, endPoint: .bottom)
        RoundedRectangle(cornerRadius: 3).fill(wood).frame(width: width, height: height)
            .background {
                if hasKnobs {
                    HStack {
                        ArtImage("mount.knob").frame(width: 20, height: height * 1.55).scaleEffect(x: -1)
                        Spacer()
                        ArtImage("mount.knob").frame(width: 20, height: height * 1.55)
                    }
                    .padding(.horizontal, -14)
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1.5)
    }
}
