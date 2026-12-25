import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import MinutesLook

/// 画面を、見本の授業で組んで画像にする。ART_PAGES に「board」のように書いたデザインだけ。
#if os(macOS)
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ART_PAGES"] != nil))
@MainActor
struct PageTests {
    init() {
        Tiles.folder = ArtRoom.root.appending(path: "Minutes.swiftpm/Sources/Assets.xcassets")
        let look = Look.shared
        look.isStill = true
        look.isPicture = true
        for design in Design.allCases where !Look.has(design.fontName) { look.add(font: ArtRoom.root.appending(path: "Parts/\(design.fontFile)")) }
    }

    @Test func drawsPages() throws {
        let names = (ProcessInfo.processInfo.environment["ART_PAGES"] ?? "").split(separator: " ").compactMap { Design(rawValue: String($0)) }
        for design in names {
            #expect(Look.has(design.fontName), "字体がない: \(design.fontName)")
            for isNight in [false, true] {
                Look.shared.wear(design, isNight: isNight)
                let tone = isNight ? "night" : "day", wide = CGSize(width: 1180, height: 796), tall = CGSize(width: 820, height: 1156)
                try write(Sample.Today(size: wide), wide, "\(design.rawValue)-today-\(tone)")
                try write(Sample.Recording(size: wide), wide, "\(design.rawValue)-recording-\(tone)")
                if !isNight {
                    try write(Sample.Today(size: tall), tall, "\(design.rawValue)-today-tall")
                    try write(Sample.Recording(size: tall), tall, "\(design.rawValue)-recording-tall")
                }
            }
        }
    }

    private func write(_ view: some View, _ size: CGSize, _ name: String) throws {
        let whole = view.frame(width: size.width, height: size.height).onBackdrop().wearsLook()
            .environment(\.colorScheme, Look.shared.scheme).environment(\.locale, Locale(identifier: "ja_JP"))
        let renderer = ImageRenderer(content: whole)
        renderer.scale = 1.5
        try ArtRoom.write(#require(renderer.cgImage), "pages/\(name)")
    }
}

/// 見本の中身
enum Sample {
    static let lessons: [LessonItem] = [
        LessonItem(id: "1", number: 1, subject: "国語", icon: "character.book.closed.ja", color: .red, time: "8:45–9:35", place: "3年2組", isOver: true, hasMinutes: true, records: [.init(id: "a", title: "「故郷」の人物の変化", icon: "doc.text")]),
        LessonItem(id: "2", number: 2, subject: "理科", icon: "flask", color: .green, time: "9:45–10:35", place: "第1理科室", isOver: true, hasMinutes: true, records: [.init(id: "b", title: "光の性質", icon: "doc.text")]),
        LessonItem(id: "3", number: 3, subject: "数学", icon: "function", color: .blue, time: "10:45–11:35", place: "3年2組", progress: 0.14, left: 43),
        LessonItem(id: "4", number: 4, subject: "英語", icon: "textformat.abc", color: .purple, time: "11:45–12:35", place: "3年2組"),
        LessonItem(id: "5", number: 5, subject: "社会", icon: "globe.asia.australia", color: .orange, time: "13:20–14:10", place: "3年2組"),
        LessonItem(id: "6", number: 6, subject: "情報", icon: "desktopcomputer", color: .teal, time: "14:20–15:10", place: "PC室"),
    ]

    struct Strip: View {
        var selected: String

        var body: some View {
            StripShelf {
                HStack(spacing: 6) {
                    ForEach([["today", "今日"], ["minutes", "議事録"], ["study", "勉強"], ["homework", "宿題"], ["settings", "設定"]], id: \.self) { page in
                        StripLabel(title: page[1], icon: page[0], isSelected: page[0] == selected, showsIcon: true)
                    }
                }
            }
        }
    }

    struct Today: View {
        var size: CGSize

        var body: some View {
            VStack(spacing: 0) {
                Strip(selected: "today")
                TodayFrame(day: TodayDay(month: 12, day: 25, weekday: "金", label: "12月25日（金）", left: 4, count: 6, minutes: 652), size: size) {
                    LookStreak(days: 12)
                } notices: {
                    VStack(alignment: .leading, spacing: 10) {
                        LookLabel("今週のまとめを作れます", icon: "calendar.badge.checkmark").font(.headline)
                        Text("今週の議事録を、科目ごとに短くまとめます。").font(.subheadline).foregroundStyle(.secondary)
                        Button("作る") {}.buttonStyle(.lookMain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lookNotice()
                } lessons: {
                    LessonTable(items: lessons, canRecord: true, record: { _ in }, open: { _ in })
                } tools: {
                    HStack { Button("ほかの授業を録音する") {}.buttonStyle(.look) }
                } homework: {
                    Homework()
                }
            }
        }
    }

    struct Homework: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                LookTitle("宿題")
                ForEach([["実験レポート", "理科　12月26日（土）まで"], ["ワークの24ページから26ページ", "理科　12月31日（木）まで"], ["「故郷」の感想文", "国語　1月8日（金）まで"]], id: \.self) { item in
                    HStack(alignment: .top, spacing: 12) {
                        LookCheck(isOn: item[0] == "実験レポート")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item[0]).font(Look.shared.font(18))
                            Text(item[1]).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    struct Recording: View {
        var size: CGSize

        var body: some View {
            RecordingFrame(size: size, progress: 0.47) {
                HStack(spacing: 14) {
                    LookIcon("function").font(.largeTitle)
                    LookTitle("数学", .page)
                    Text("3時間目").foregroundStyle(.secondary)
                    LookLamp(text: "録音中", isRunning: true)
                    Spacer()
                    Text("11:36 に自動で終わります").foregroundStyle(.secondary)
                }
            } clock: {
                VStack(spacing: 6) {
                    LookClock(text: "23:47", isRunning: true)
                    LookWave(level: 0.5, isRunning: true)
                }
            } note: {
                Text("画面が暗くなっても、録音は続きます。").font(.subheadline).foregroundStyle(.secondary)
            } live: {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(["23:12 先生　じゃあ、二次関数のグラフのかき方に入ります。", "23:20 先生　まず頂点を求めます。ここ、テストに出すので線を引いておいてください。", "23:38 生徒　先生、a がマイナスの時はどうなりますか。"], id: \.self) { Text($0) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .lookCard()
            } marks: {
                VStack(spacing: 18) {
                    HStack(spacing: 18) {
                        MarkTile(name: "important", label: "大事な所", count: 2, isPressed: false)
                        MarkTile(name: "exam", label: "テスト", count: 0, isPressed: false)
                    }
                    HStack(spacing: 18) {
                        MarkTile(name: "homework", label: "宿題", count: 7, isPressed: true)
                        MarkTile(name: "unclear", label: "わからない", count: 5, isPressed: false)
                    }
                }
            } tools: {
                LookSegments(label: "話している人", choices: [("teacher", "先生"), ("student", "生徒")], selection: .constant("teacher"))
                Button {} label: { LookLabel("iPad のマイク", icon: "mic").frame(maxWidth: .infinity) }.buttonStyle(.look)
                Button {} label: { LookLabel("板書を撮る", icon: "camera").frame(maxWidth: .infinity) }.buttonStyle(.look)
            } stops: {
                HStack(spacing: 16) {
                    Button {} label: { LookLabel("一時停止", icon: "pause.fill").frame(maxWidth: .infinity) }.buttonStyle(.look)
                    Button {} label: { LookLabel("終える", icon: "stop.fill").frame(maxWidth: .infinity) }.buttonStyle(.lookMain(Paper.record))
                }
                .controlSize(.large)
            }
        }
    }
}
#endif
