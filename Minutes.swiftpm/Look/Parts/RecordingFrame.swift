import SwiftUI

/// 録音の画面の並べ方。中身は、アプリの側で作って渡す。
public struct RecordingFrame<Header: View, Clock: View, Note: View, Live: View, Marks: View, Tools: View, Stops: View>: View {
    var size: CGSize
    /// 授業のどこまで来たか（0 から 1）。時間割にない時は nil。
    var progress: Double?
    /// 付けた印
    var points: [LessonPoint]
    /// 科目の名前と、授業の長さ（分）
    var title: String
    var minutes: Int
    var header: Header
    var clock: Clock
    var note: Note
    var live: Live
    var marks: Marks
    var tools: Tools
    var stops: Stops
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        size: CGSize, progress: Double?, points: [LessonPoint] = [], title: String = "", minutes: Int = 50, @ViewBuilder header: () -> Header, @ViewBuilder clock: () -> Clock, @ViewBuilder note: () -> Note,
        @ViewBuilder live: () -> Live, @ViewBuilder marks: () -> Marks, @ViewBuilder tools: () -> Tools, @ViewBuilder stops: () -> Stops
    ) {
        self.size = size
        self.progress = progress
        self.points = points
        self.title = title
        self.minutes = minutes
        self.header = header()
        self.clock = clock()
        self.note = note()
        self.live = live()
        self.marks = marks()
        self.tools = tools()
        self.stops = stops()
    }

    var isWide: Bool { size.width > size.height }

    public var body: some View { page(isLarge: typeSize.isAccessibilitySize).environment(\.lookCourse, LessonCourse(progress: progress, points: points, title: title, minutes: minutes)) }

    @ViewBuilder private func page(isLarge: Bool) -> some View {
        if isLarge {
            // とても大きい文字では 1 画面に入らないので、操作を先に出し、残りは送って見る
            LookScroll {
                VStack(spacing: 20) {
                    header
                    clock
                    stops
                    marks.frame(height: 640)
                    note
                    tools
                    live.frame(height: 480)
                }
                .padding(24)
            }
        } else {
            switch Look.shared.design {
            case .board: VStack(spacing: 0) {
                arranged.padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 22)
                BoardTray(left: 1 - (progress ?? 0) * 0.9)
            }
            case .note: VStack(spacing: 0) {
                arranged.padding(.leading, 104).padding(.trailing, 34).padding(.top, 14).padding(.bottom, 32)
                NoteRuler(progress: progress).padding(.horizontal, 30).padding(.bottom, 12)
            }
            .background { NoteBinding() }
            case .station: StationRecording(frame: self)
            case .stars: StarsRecording(frame: self)
            case .tape: TapeRecording(frame: self)
            case .ink: InkRecording(frame: self)
            default: arranged.padding(24)
            }
        }
    }

    private var arranged: some View {
        VStack(spacing: 16) {
            header
            if isWide {
                HStack(spacing: 34) {
                    VStack(spacing: 14) { sound }
                    controls.frame(width: max(400, (size.width * 0.42).rounded()))
                }
            } else {
                sound
                controls.frame(height: (size.height * 0.45).rounded())
            }
        }
    }

    /// 時計と波と、文字になった所
    @ViewBuilder private var sound: some View {
        let isBelow = Look.shared.design == .note
        clock
        if !isBelow { note }
        // 波を書くペンが、文字にかぶらないようにする
        live.zIndex(1)
        if isBelow { note }
    }

    private var controls: some View {
        VStack(spacing: 18) {
            marks
            HStack(spacing: 16) { tools }
            stops
        }
    }
}

/// 送って見る所。試し見の画像を作る時は、送らずに上だけを見せる。
struct LookScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if Look.shared.isPicture {
            Color.clear.overlay(alignment: .top) { content }.clipped()
        } else {
            ScrollView { content }
        }
    }
}
