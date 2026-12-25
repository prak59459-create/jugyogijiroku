import MinutesArt
import SwiftUI

/// 墨の録音の画面。左に、声が山水になっていく巻物。右に、大きな石の判。
struct InkRecording<Header: View, Clock: View, Note: View, Live: View, Marks: View, Tools: View, Stops: View>: View {
    var frame: RecordingFrame<Header, Clock, Note, Live, Marks, Tools, Stops>

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) { frame.header }.environment(\.lookIsBare, true).frame(minHeight: 54)
                .padding(.bottom, 6)
                .overlay(alignment: .bottom) { InkRule(seed: 3).fill(Paper.named("sumi")).frame(height: 5).padding(.horizontal, -12) }
            if frame.isWide { wide } else { tall }
        }
        .padding(.horizontal, 30).padding(.top, 12).padding(.bottom, 24)
    }

    private var wide: some View {
        let right = max(400, (frame.size.width * 0.43).rounded()), left = frame.size.width - 60 - 32 - right
        return HStack(spacing: 32) {
            VStack(spacing: 12) {
                frame.clock.frame(height: min(left * 0.68 + InkMeter<EmptyView, EmptyView>.under, frame.size.height - 330))
                note
                frame.live.frame(maxHeight: .infinity)
            }
            controls.frame(width: right)
        }
    }

    private var tall: some View {
        let low = (frame.size.height * 0.39).rounded(), wide = frame.size.width - 60
        return VStack(spacing: 14) {
            frame.clock.frame(height: min(wide * 0.6 + InkMeter<EmptyView, EmptyView>.under, frame.size.height - low - 330))
            note
            frame.live.frame(maxHeight: .infinity)
            controls.frame(height: low)
        }
    }

    private var note: some View { frame.note.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }

    private var controls: some View {
        VStack(spacing: 16) {
            frame.marks
            HStack(spacing: 12) { frame.tools }.controlSize(frame.isWide ? .mini : .regular)
            frame.stops
        }
    }
}

/// 横に広げた巻物。空に時刻、下に、授業のどこまで来たかの線。
struct InkMeter<Clock: View, Wave: View>: View {
    @ViewBuilder var clock: Clock
    @ViewBuilder var wave: Wave
    @Environment(\.lookCourse) private var course

    /// 巻物の下の、線の高さ
    static var under: CGFloat { 52 }

    var body: some View {
        GeometryReader { place in
            let zoom = min(1, max(place.size.width, 1) / 440)
            VStack(spacing: 6) {
                Emaki {
                    wave.overlay(alignment: .top) { clock.scaleEffect(zoom, anchor: .top).padding(.top, 10).allowsHitTesting(false) }
                }
                InkCourse(course: course).frame(height: InkMeter.under - 6)
            }
        }
    }
}

/// 絵の巻物。左と右に、巻いた紙と、軸。
struct Emaki<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.vertical, 18)
            .background { cloth }
            .padding(.leading, 20).padding(.trailing, 30)
            .overlay(alignment: .leading) { EmakiRoll().frame(width: 24) }
            .overlay(alignment: .trailing) { EmakiRoll().frame(width: 34) }
            .padding(.vertical, 8)
            .background { RoundedRectangle(cornerRadius: 6).fill(.black.opacity(Look.shared.isNight ? 0.5 : 0.24)).padding(.horizontal, 8).padding(.vertical, 16).blur(radius: 9).offset(y: 8) }
    }

    private var cloth: some View {
        Paper.named("cloth")
            .overlay(alignment: .top) { Paper.named("band").frame(height: 3).padding(.top, 11) }
            .overlay(alignment: .bottom) { Paper.named("band").frame(height: 3).padding(.bottom, 11) }
    }
}

/// 巻いた紙
private struct EmakiRoll: View {
    var body: some View {
        let paper = LinearGradient(colors: [Paper.named("silkShade"), Paper.named("silk"), Paper.named("hairline")], startPoint: .leading, endPoint: .trailing)
        let wood = LinearGradient(colors: [Paper.named("rodLight"), Paper.named("rod"), Paper.named("rodDark")], startPoint: .leading, endPoint: .trailing)
        RoundedRectangle(cornerRadius: 4).fill(paper)
            .shadow(color: .black.opacity(0.28), radius: 3, x: 1, y: 2)
            .background { RoundedRectangle(cornerRadius: 3).fill(wood).frame(width: 12).padding(.vertical, -9) }
            .padding(.vertical, -4)
    }
}

/// 授業の始まり（右）から終わり（左）までの、筆の線。今の所に舟、付けた印の所に判。
private struct InkCourse: View {
    var course: LessonCourse

    var body: some View {
        GeometryReader { place in
            let left: CGFloat = 20, right = place.size.width - 24, y = place.size.height * 0.72
            InkRule(seed: 5).fill(Paper.named("usu").opacity(0.55)).frame(width: right - left, height: 5).scaleEffect(x: -1).position(x: (left + right) / 2, y: y)
            if let progress = course.progress {
                let here = right - (right - left) * min(max(progress, 0), 1), long = max(right - here, 1)
                InkRule(seed: 8).fill(Paper.named("sumi")).frame(width: right - left, height: 9).scaleEffect(x: -1)
                    .mask(alignment: .trailing) { Rectangle().frame(width: long) }
                    .position(x: (left + right) / 2, y: y)
                ForEach(course.points) { point in
                    CourseSeal(name: point.name).position(x: right - (right - left) * min(max(point.place, 0), 1), y: y - 16)
                }
                ArtView("boat.small").frame(width: 48, height: 32).position(x: here, y: y - 11)
            }
        }
        .animation(Look.shared.moves ? .spring(duration: 0.5, bounce: 0.35) : nil, value: course.points)
        .accessibilityHidden(true)
    }
}

/// 付けた印の、小さな判
private struct CourseSeal: View {
    var name: String

    var body: some View {
        ArtImage("mark." + name).frame(width: 19, height: 19).padding(2)
            .background { SealShape(seed: 5, chips: 4).fill(Paper.named(name)) }
            .transition(.scale(scale: 3).combined(with: .opacity))
    }
}

/// 録音している時間。筆で書いた数字。
struct InkClock: View {
    var text: String

    var body: some View {
        let isLong = text.count > 5
        ArtDigits(text: text, size: isLong ? CGSize(width: 46, height: 80) : CGSize(width: 62, height: 107.5), colon: isLong ? 22 : 30, spacing: 0)
    }
}
