import Charts
import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI
import UIKit

/// 続けて録った日数と、録った授業の数を色で見せるカレンダー
struct StreakPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = Day(), counts = Dictionary(grouping: model.lessons.lessons.values, by: \.date).mapValues(\.count)
        let streak = Records.streak(Set(counts.keys), timetable: model.settings.timetable, until: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 40) {
                    number(streak.current, "今、続いている日数")
                    number(streak.longest, "いちばん長く続いた日数")
                    number(counts.count, "録った日数")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("この半年").font(.headline)
                    HeatMap(counts: counts, today: today)
                    HStack(spacing: 6) {
                        Text("少ない")
                        ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(HeatMap.color($0)).frame(width: 14, height: 14) }
                        Text("多い")
                    }
                    .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Text("授業のある日に録ると、1日ずつ増えます。休みの日は数えず、途切れたことにもなりません。").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onBackdrop()
        .navigationTitle("続いた日数")
    }

    private func number(_ value: Int, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)").font(.largeTitle.bold()).monospacedDigit()
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 週を横、曜日を縦に並べた、色の付いたカレンダー
private struct HeatMap: View {
    var counts: [Day: Int]
    var today: Day
    /// 半年
    private static let weeks = 26

    var body: some View {
        let first = Timetable.monday(of: today).adding(-7 * (HeatMap.weeks - 1))
        let days = counts.keys.filter { $0 >= first && $0 <= today }.count
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<HeatMap.weeks, id: \.self) { week in
                    let monday = first.adding(week * 7)
                    // 月の変わる週にだけ、月を書く
                    let month: String = week == 0 || monday.day <= 7 ? "\(monday.month)月" : " "
                    VStack(spacing: 4) {
                        Text(month).font(.caption2).foregroundStyle(.secondary).fixedSize().frame(width: 22, height: 16, alignment: .leading)
                        ForEach(0..<7, id: \.self) { offset in square(monday.adding(offset)) }
                    }
                }
            }
        }
        .defaultScrollAnchor(.trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("この半年に録った日のカレンダー")
        .accessibilityValue("\(days)日")
    }

    private func square(_ day: Day) -> some View {
        let color: Color = day > today ? Color.clear : HeatMap.color(counts[day] ?? 0)
        return RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 22, height: 22)
            .overlay { if day == today { RoundedRectangle(cornerRadius: 4).stroke(Paper.ink, lineWidth: 1.5) } }
    }

    static func color(_ count: Int) -> Color {
        count == 0 ? Color.secondary.opacity(0.14) : Paper.named("green").opacity(min(0.3 + Double(count) * 0.16, 1))
    }
}

/// よく出た言葉と、先生の口ぐせ
struct WordRankingPage: View {
    private enum Span: Int, CaseIterable, Identifiable {
        case week = 7, month = 31, all = 0
        var id: Int { rawValue }
        var label: String { self == .week ? "1週間" : self == .month ? "1か月" : "全部" }
    }

    @Environment(AppModel.self) private var model
    @State private var subject = ""
    @State private var span = Span.month
    @State private var words: [Records.Word] = []
    @State private var habits: [Records.Word] = []
    @State private var isReading = true

    var body: some View {
        List {
            Section {
                Picker("期間", selection: $span) { ForEach(Span.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                Picker("科目", selection: $subject) {
                    Text("全科目").tag("")
                    ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
                }
            }
            if isReading {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Section("よく出た言葉") {
                    if words.isEmpty { Text("この期間の文字起こしは、まだありません。").foregroundStyle(.secondary) } else { chart }
                }
                Section {
                    if habits.isEmpty { Text("まだ見つかっていません。").foregroundStyle(.secondary) }
                    ForEach(habits) { LabeledContent($0.text, value: "\($0.count)回") }
                } header: {
                    Text(teacher.map { "\($0)先生の口ぐせ" } ?? "先生の口ぐせ")
                } footer: {
                    Text("話し始めと話し終わりに、3回より多く出た言葉です。科目を選ぶと、その科目の先生だけになります。")
                }
            }
        }
        .navigationTitle("よく出た言葉")
        .task(id: "\(subject)-\(span.rawValue)") { await count() }
    }

    private var chart: some View {
        Chart(words.prefix(20)) { word in
            BarMark(x: .value("回数", word.count), y: .value("言葉", word.text))
                .foregroundStyle(Paper.accent)
                .annotation(position: .trailing) { Text("\(word.count)").font(.caption).foregroundStyle(.secondary) }
        }
        .chartXAxis(.hidden)
        .frame(height: CGFloat(min(words.count, 20)) * 32 + 20)
    }

    /// 選んだ科目の先生の名前。「先生」は付けない。
    private var teacher: String? {
        let timetable = model.settings.timetable
        guard !subject.isEmpty, let details = timetable.details else { return nil }
        for (weekday, periods) in timetable.subjects {
            for (period, name) in periods where name == subject {
                if let teacher = details[Timetable.key(weekday, period)]?.teacher, !teacher.isEmpty { return teacher.replacingOccurrences(of: "先生", with: "") }
            }
        }
        return nil
    }

    private func count() async {
        isReading = true
        let start = span == .all ? nil : Day().adding(-span.rawValue)
        let lessons = model.lessons.lessons.values.filter { lesson in
            (subject.isEmpty || lesson.subject == subject) && (start.map { lesson.date >= $0 } ?? true) && !model.isShut(lesson.id)
        }
        let files = lessons.compactMap { model.lessons.transcriptURL($0.id) }
        let work = Task.detached(priority: .userInitiated) { () -> (words: [Records.Word], habits: [Records.Word]) in
            let spoken = files.flatMap { file -> [Utterance] in
                guard !Task.isCancelled, let transcript = try? JSONFile.read(Transcript.self, at: file) else { return [] }
                return transcript.spoken
            }
            return (Records.words(in: spoken.map(\.text)), Records.habits(in: spoken))
        }
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled else { return }
        words = result.words
        habits = result.habits
        isReading = false
    }
}

/// 1 週間の授業新聞
struct NewspaperPage: View {
    private struct Made: Sendable {
        /// 議事録のある週。新しい順。
        var weeks: [Day]
        var week: Day
        var paper: Newspaper?
    }

    @Environment(AppModel.self) private var model
    /// 選んだ週。nil の時は、いちばん新しい週。
    @State private var week: Day?
    /// nil の間は、作っている途中
    @State private var made: Made?

    var body: some View {
        ScrollView {
            if let paper = made?.paper {
                NewspaperSheet(paper: paper, isWide: true).padding(28).frame(maxWidth: 960).frame(maxWidth: .infinity)
            } else if made == nil {
                ProgressView().padding(.top, 80).frame(maxWidth: .infinity)
            } else {
                LookEmpty("まだ授業新聞はありません", systemImage: "newspaper", description: Text("議事録ができると、その週に習ったことを1枚にまとめます。")).padding(.top, 80)
            }
        }
        .onBackdrop()
        .navigationTitle("授業新聞")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let made, let index = made.weeks.firstIndex(of: made.week) {
                Button("前の週", systemImage: "chevron.left") { week = made.weeks[index + 1] }.disabled(index + 1 >= made.weeks.count)
                Button("次の週", systemImage: "chevron.right") { week = made.weeks[index - 1] }.disabled(index == 0)
            }
            if let paper = made?.paper { SheetShareButton(name: "授業新聞_\(paper.monday)") { NewspaperSheet(paper: paper, isWide: false).padding(28) } }
        }
        .task(id: week) { await make() }
    }

    /// 授業がたまると時間がかかるので、裏で作る
    private func make() async {
        let chosen = week, minutes = model.readableMinutes, lessons = Array(model.lessons.lessons.values), homework = Array(model.library.homework.values)
        let result = await Task.detached(priority: .userInitiated) { () -> Made in
            let weeks = Newspaper.weeks(minutes), week = chosen ?? weeks.first ?? Day()
            return Made(weeks: weeks, week: week, paper: Newspaper.make(week: week, minutes: minutes, lessons: lessons, homework: homework))
        }.value
        if !Task.isCancelled { made = result }
    }
}

private struct NewspaperSheet: View {
    var paper: Newspaper
    var isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .lastTextBaseline) {
                Text("授業新聞").font(.system(.largeTitle, design: .serif).bold())
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("第\(paper.number)号").font(.headline)
                    Text("\(paper.monday.label)〜\(paper.monday.adding(6).label)")
                    Text("授業 \(paper.lessonCount)回\(paper.seconds >= 60 ? "、\(TermReview.hours(paper.seconds))" : "")")
                }
                .font(.subheadline)
            }
            Rectangle().fill(Paper.ink).frame(height: 3)
            if let top = paper.articles.first { article(top, isTop: true) }
            let rest = Array(paper.articles.dropFirst())
            if !rest.isEmpty {
                Rectangle().fill(Paper.ink.opacity(0.4)).frame(height: 1)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: isWide ? 3 : 2), alignment: .leading, spacing: 24) {
                    ForEach(rest) { article($0, isTop: false) }
                }
            }
            Rectangle().fill(Paper.ink.opacity(0.4)).frame(height: 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: isWide ? 3 : 2), alignment: .leading, spacing: 20) {
                column("宿題", paper.homework, empty: "ありません")
                column("テスト", paper.exams, empty: "予定はありません")
                column("今週の言葉", paper.words.map { "\($0.text)（\($0.count)回）" }, empty: "ありません")
            }
        }
        .foregroundStyle(Paper.ink)
    }

    private func article(_ article: Newspaper.Article, isTop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SubjectLabel(subject: article.subject).font(.subheadline.bold())
            Text(article.headline.isEmpty ? "\(article.subject)の授業" : article.headline)
                .font(.system(isTop ? .title : .title3, design: .serif).bold())
            Text(article.lessons.joined(separator: "\n")).font(.caption).foregroundStyle(.secondary)
            ForEach(article.points, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("■").font(.caption2)
                    Text(point)
                }
                .font(.system(isTop ? .body : .callout, design: .serif))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func column(_ title: String, _ lines: [String], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if lines.isEmpty { Text(empty).foregroundStyle(.secondary) }
            ForEach(lines, id: \.self) { Text($0) }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension TermReview {
    /// 「12時間30分」
    static func hours(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes)分" : "\(minutes / 60)時間\(minutes % 60 == 0 ? "" : "\(minutes % 60)分")"
    }
}

/// 学期のふりかえり
struct TermPage: View {
    @Environment(AppModel.self) private var model
    @State private var term: SchoolTerm?

    var body: some View {
        let lessons = Array(model.lessons.lessons.values), minutes = model.readableMinutes
        let terms = TermReview.terms(lessons.map(\.date) + minutes.map(\.date)), shown = term ?? terms.first
        ScrollView {
            if let shown {
                let review = TermReview.make(
                    shown, minutes: minutes, lessons: lessons, cards: Array(model.study.data.cards.values),
                    homework: Array(model.library.homework.values), timetable: model.settings.timetable, today: Day())
                TermSheet(review: review).padding(28).frame(maxWidth: 860).frame(maxWidth: .infinity)
                    .toolbar {
                        ToolbarPicker(title: "学期", current: shown.label, selection: Binding(get: { shown }, set: { term = $0 })) {
                            ForEach(terms) { Text($0.label).tag($0) }
                        }
                        SheetShareButton(name: "ふりかえり_\(shown.label)") { TermSheet(review: review).padding(28) }
                    }
            } else {
                LookEmpty("まだふりかえるものがありません", systemImage: "flag.checkered", description: Text("授業を録ると、学期ごとに、聞いた時間や覚えた言葉をまとめます。")).padding(.top, 80)
            }
        }
        .onBackdrop()
        .navigationTitle("学期のふりかえり")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TermSheet: View {
    var review: TermReview

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("\(review.term.label)のふりかえり").font(.title.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 3), alignment: .leading, spacing: 16) {
                card("聞いた時間", TermReview.hours(review.seconds), "\(review.lessonCount)回の授業")
                card("録った日", "\(review.days)日", "最長 \(review.streak)日続いた")
                card("覚えた言葉", "\(review.learned)語", "カード \(review.cards)枚のうち")
                card("終えた宿題", "\(review.homeworkDone)件", "\(review.homework)件のうち")
                card("議事録", "\(review.letters.formatted())字", "原稿用紙 \(review.letters / 400)枚分")
                card("いちばん多い科目", review.subjects.first?.name ?? "–", review.subjects.first.map { "\($0.lessons)回" } ?? "")
            }
            if !review.subjects.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("科目ごとの回数").font(.headline)
                    Chart(review.subjects) { subject in
                        BarMark(x: .value("回数", subject.lessons), y: .value("科目", subject.name))
                            .foregroundStyle(Paper.accent)
                            .annotation(position: .trailing) { Text("\(subject.lessons)回").font(.caption).foregroundStyle(.secondary) }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(review.subjects.count) * 36 + 20)
                }
            }
            if !review.words.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("よく出た言葉").font(.headline)
                    Text(review.words.map(\.text).joined(separator: "　")).font(.title3).lineSpacing(8)
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Paper.card, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// 画面に出したものを、A4 の 1 枚の PDF にして送る
private struct SheetShareButton<Sheet: View>: View {
    var name: String
    @ViewBuilder var sheet: () -> Sheet
    @Environment(AppModel.self) private var model
    @State private var file: SharedFile?

    private struct SharedFile: Identifiable {
        var url: URL
        var id: String { url.path }
    }

    var body: some View {
        Button("PDF にして送る", systemImage: "square.and.arrow.up") { make() }
            .sheet(item: $file) { ActivityView(items: [$0.url]) }
    }

    private func make() {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        // 科目の色を使うので、アプリのデータも渡す
        let data = NSMutableData()
        Look.shared.printed { print(into: data, page) }
        model.attempt {
            guard data.length > 0 else { throw CocoaError(.fileWriteUnknown) }
            let url = FileManager.default.temporaryDirectory.appending(path: "\(name).pdf")
            try (data as Data).write(to: url)
            file = SharedFile(url: url)
        }
    }

    private func print(into data: NSMutableData, _ page: CGRect) {
        let content = sheet().frame(width: 760, alignment: .topLeading).environment(model).environment(\.colorScheme, .light)
            .foregroundStyle(Paper.ink, Paper.faint).background(Color.white)
        ImageRenderer(content: content).render { size, draw in
            var box = page
            guard size.width > 0, size.height > 0, let consumer = CGDataConsumer(data: data as CFMutableData), let canvas = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            // 1 枚に収まるように縮めて、上にそろえて入れる
            let scale = min(page.width / size.width, page.height / size.height)
            canvas.beginPDFPage(nil)
            canvas.translateBy(x: (page.width - size.width * scale) / 2, y: page.height - size.height * scale)
            canvas.scaleBy(x: scale, y: scale)
            draw(canvas)
            canvas.endPDFPage()
            canvas.closePDF()
        }
    }
}

/// iPadOS の「送る」の画面
struct ActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// 「今日」に出す、続いた日数
public struct StreakButton: View {
    public init() {}

    @Environment(AppModel.self) private var model

    public var body: some View {
        let streak = Records.streak(Set(model.lessons.lessons.values.map(\.date)), timetable: model.settings.timetable, until: Day())
        if streak.current > 1 {
            NavigationLink { StreakPage() } label: { LookStreak(days: streak.current) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(streak.current)日続けて録っています")
        }
    }
}
