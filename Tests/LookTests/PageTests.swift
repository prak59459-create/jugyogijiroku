import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import MinutesArt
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
        if !Look.has("DotGothic16-Regular") { look.add(font: ArtRoom.root.appending(path: "Parts/font-dots.ttf")) }
        if !Look.has("MochiyPopOne-Regular") { look.add(font: ArtRoom.root.appending(path: "Parts/font-pop.ttf")) }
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
                try write(Sample.Notebook(), wide, "\(design.rawValue)-notebook-\(tone)")
                try write(Sample.Controls(), wide, "\(design.rawValue)-controls-\(tone)")
                if !isNight {
                    try write(Sample.Today(size: tall), tall, "\(design.rawValue)-today-tall")
                    try write(Sample.Recording(size: tall), tall, "\(design.rawValue)-recording-tall")
                }
            }
        }
    }

    private func write(_ view: some View, _ size: CGSize, _ name: String) throws {
        let whole = view.frame(width: size.width, height: size.height).onBackdrop().wearsLook()
            .environment(\.colorScheme, Look.shared.isDark ? .dark : .light).environment(\.locale, Locale(identifier: "ja_JP"))
        let renderer = ImageRenderer(content: whole)
        renderer.scale = 1.5
        try ArtRoom.write(#require(renderer.cgImage), "pages/\(name)")
    }
}

/// 見本の中身
@MainActor
enum Sample {
    static var lessons: [LessonItem] { [
        LessonItem(id: "1", number: 1, subject: "国語", icon: "character.book.closed.ja", color: Paper.named("red"), time: "8:45–9:35", start: 525, end: 575, place: "3年2組", isOver: true, hasMinutes: true, records: [.init(id: "a", title: "「故郷」の人物の変化", icon: "doc.text")]),
        LessonItem(id: "2", number: 2, subject: "理科", icon: "flask", color: Paper.named("green"), time: "9:45–10:35", start: 585, end: 635, place: "第1理科室", isOver: true, hasMinutes: true, records: [.init(id: "b", title: "光の性質", icon: "doc.text")]),
        LessonItem(id: "3", number: 3, subject: "数学", icon: "function", color: Paper.named("blue"), time: "10:45–11:35", start: 645, end: 695, place: "3年2組", progress: 0.14, left: 43),
        LessonItem(id: "4", number: 4, subject: "英語", icon: "textformat.abc", color: Paper.named("purple"), time: "11:45–12:35", start: 705, end: 755, place: "3年2組"),
        LessonItem(id: "5", number: 5, subject: "社会", icon: "globe.asia.australia", color: Paper.named("orange"), time: "13:20–14:10", start: 800, end: 850, place: "3年2組"),
        LessonItem(id: "6", number: 6, subject: "情報", icon: "desktopcomputer", color: Paper.named("teal"), time: "14:20–15:10", start: 860, end: 910, place: "PC室"),
    ] }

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
                SizeReader { size in page(size) }
            }
        }

        private func page(_ size: CGSize) -> some View {
            TodayFrame(day: TodayDay(month: 12, day: 25, weekday: "金", label: "12月25日（金）", left: 4, count: 6, minutes: 652), size: size) {
                LookStreak(days: 12)
            } notices: {
                VStack(alignment: .leading, spacing: 10) {
                    LookLabel("今週のまとめを作れます", icon: "calendar.badge.checkmark").font(Look.shared.font(18, relativeTo: .headline))
                    Text("今週の議事録を、科目ごとに短くまとめます。").font(.look(.subheadline)).lookFaint()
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

    struct Homework: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                LookTitle("宿題")
                ForEach([["実験レポート", "理科　12月26日（土）まで"], ["ワークの24ページから26ページ", "理科　12月31日（木）まで"], ["「故郷」の感想文", "国語　1月8日（金）まで"]], id: \.self) { item in
                    HStack(alignment: .top, spacing: 12) {
                        LookCheck(isOn: item[0] == "実験レポート")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item[0]).font(Look.shared.font(18))
                            Text(item[1]).font(.look(.subheadline)).lookFaint()
                        }
                    }
                }
            }
        }
    }

    struct Recording: View {
        var size: CGSize
        private let points: [LessonPoint] = [
            LessonPoint(id: 0, name: "important", place: 0.08), LessonPoint(id: 1, name: "homework", place: 0.18), LessonPoint(id: 2, name: "important", place: 0.25),
            LessonPoint(id: 3, name: "unclear", place: 0.34), LessonPoint(id: 4, name: "exam", place: 0.42),
        ]

        var body: some View {
            RecordingFrame(size: size, progress: 0.47, points: points, title: "数学") {
                HStack(spacing: 14) {
                    LookIcon("function").font(.look(.largeTitle))
                    LookTitle("数学", .page)
                    Text("3時間目").lookFaint()
                    LookLamp(text: "録音中", isRunning: true)
                    Spacer()
                    Text("11:36 に自動で終わります").lookFaint()
                }
            } clock: {
                LookMeter(text: "23:47", level: 0.5, isRunning: true)
            } note: {
                Text("画面が暗くなっても、録音は続きます。").font(.look(.subheadline)).lookFaint()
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
                Button {} label: { LookLabel("iPad のマイク", icon: "mic").lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(.look)
                Button {} label: { LookLabel("板書を撮る", icon: "camera").frame(maxWidth: .infinity) }.buttonStyle(.look)
            } stops: {
                HStack(spacing: 16) {
                    Button {} label: { LookLabel("一時停止", icon: "pause.fill").frame(maxWidth: .infinity) }.buttonStyle(.look)
                    Button {} label: { LookLabel("終える", icon: "stop.fill").frame(maxWidth: .infinity) }.buttonStyle(.look(Paper.record))
                }
                .controlSize(.large)
            }
        }
    }

    /// 議事録のページ。本物は Notebook/NotebookView.swift。
    struct Notebook: View {
        var body: some View {
            VStack(spacing: 0) {
                Strip(selected: "minutes")
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 14) {
                            Text("2026年12月25日（金）")
                            Text("2時間目")
                            LookIcon("flask")
                            Text("理科")
                        }
                        .lookFaint()
                        LookTitle("光の性質と、レンズのはたらき", .page)
                    }
                    .padding(.leading, 92).padding(.top, 26).padding(.bottom, 12)
                    part("要点", [("0:42", "光は、同じ物の中では**まっすぐ進む**。"), ("3:15", "ちがう物に入る時は、境目で折れ曲がる（**屈折**）。"), ("", "空気から水に入ると、曲がった角は入った角より小さい。")])
                    part("質疑応答", [("12:08", "なぜ虹は 7 色に見えるの？ → 色ごとに**曲がり方がちがう**から。")])
                    part("宿題", [("44:30", "ワークの 24 ページから 26 ページ（12月31日まで）")])
                }
                .font(.look(.body))
                .background(alignment: .leading) { LookMargin().padding(.leading, 76) }
                .frame(maxWidth: 820, maxHeight: .infinity, alignment: .top)
                .padding(.bottom, 10)
                HStack(spacing: 14) {
                    Button {} label: { LookIcon("play.fill") }.buttonStyle(LookRoundStyle())
                    Text("12:08").monospacedDigit()
                    LookSlider(value: .constant(0.36), in: 0...1, label: "再生位置")
                    Text("49:50").monospacedDigit()
                }
                .font(.look(.body))
                .padding(.horizontal, 20).padding(.vertical, 6)
                .lookBar()
            }
        }

        private func part(_ title: String, _ lines: [(String, String)]) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                LookHeading(title).padding(.leading, 92).padding(.top, 20).padding(.bottom, 6)
                ForEach(lines, id: \.1) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(line.0).font(.look(.footnote)).monospacedDigit().foregroundStyle(Paper.accent).frame(width: 68, alignment: .trailing).padding(.trailing, 24)
                        Text(Look.shared.design.bullet).foregroundStyle(Paper.accent).padding(.trailing, 8)
                        LookLine(marked(line.1))
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 7)
                    .overlay(alignment: .bottom) { Paper.rule.frame(height: 1) }
                }
            }
        }

        private func marked(_ text: String) -> AttributedString { (try? AttributedString(markdown: text)) ?? AttributedString(text) }
    }

    /// 設定や一覧に出てくる部品
    struct Controls: View {
        var body: some View {
            VStack(spacing: 0) {
                Strip(selected: "settings")
                HStack(alignment: .top, spacing: 40) {
                    list.frame(width: 470)
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(spacing: 12) {
                            LookTag("大事な所", icon: "star.fill", color: "important")
                            LookTag("テスト", icon: "exam", color: "exam")
                            LookTag("宿題", color: "homework")
                            LookTag("わからない", color: "unclear")
                        }
                        HStack(spacing: 14) {
                            Button {} label: { LookLabel("これまでの授業", icon: "minutes") }.buttonStyle(.look)
                            Button("作る") {}.buttonStyle(.lookMain)
                            Button {} label: { LookLabel("録音", icon: "mic.fill") }.buttonStyle(.lookMain(Paper.record)).controlSize(.large)
                            Button {} label: { LookIcon("pause.fill") }.buttonStyle(LookRoundStyle())
                        }
                        LookSegments(label: "昼と夜", choices: Tone.allCases.map { ($0, $0.label) }, selection: .constant(.day))
                        Text("議事録と文字起こしを検索").lookFaint().frame(maxWidth: .infinity, alignment: .leading).lookField()
                        ProgressView(value: 0.62) { Text("文字にしています").font(.look(.subheadline)) }.progressViewStyle(LookProgressStyle())
                        HStack(spacing: 26) {
                            LookStreak(days: 12)
                            LookCheck(isOn: true)
                            LookCheck(isOn: false)
                        }
                        HStack(alignment: .top, spacing: 24) {
                            VStack(alignment: .leading, spacing: 6) {
                                LookTitle("カードの答え", .item)
                                Text("光が、ちがう物との境目で折れ曲がること。").font(.look(.body))
                            }
                            .padding(18).lookCard(seed: 4)
                            LookEmpty("宿題はありません", systemImage: "checklist", description: Text("議事録に書かれた宿題がここに並びます。")).frame(width: 260, height: 250)
                        }
                    }
                }
                .padding(28)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }

        private var list: some View {
            VStack(alignment: .leading, spacing: 0) {
                LookCaption("授業").padding(.leading, 16)
                row { LookLabel("時間割", icon: "calendar") }
                row { LookLabel("科目と議事録の項目", icon: "books.vertical") }
                row(isSelected: true) { LookLabel("専門用語の辞書", icon: "character.book.closed") }
                LookCaption("電池").padding(.leading, 16).padding(.top, 22)
                row { Toggle("触らない時は画面を暗くする", isOn: .constant(true)).toggleStyle(LookToggleStyle()) }
                row { Toggle("文字起こしと議事録は充電中だけ", isOn: .constant(false)).toggleStyle(LookToggleStyle()) }
                Text("録音や処理の間は、自動ロックの時間が過ぎても画面を消さず、代わりに真っ暗にします。").lookFoot().padding(16)
                LookCaption("ふりかえる").padding(.leading, 16).padding(.top, 10)
                row { LookLabel("授業新聞", icon: "newspaper") }
                row { LookLabel("よく出た言葉", icon: "chart.bar.xaxis") }
                row { LookLabel("学期のふりかえり", icon: "flag.checkered") }
            }
            .font(.look(.body))
        }

        private func row(isSelected: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
            content().padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).background { LookRow(isSelected: isSelected) }
        }
    }
}
#endif
