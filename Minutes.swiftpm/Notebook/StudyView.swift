import Charts
import MinutesCore
import MinutesEngine
import MinutesModel
import SwiftUI

/// 勉強のページ。復習、小テスト、英単語、テスト対策、計画、苦手な科目、全部の授業への質問。
public struct StudyView: View {
    public init() {}

    @Environment(AppModel.self) private var model

    public var body: some View {
        @Bindable var model = model
        let today = Day(), cards = model.readableCards
        let due = model.cardsForToday(today), wrong = cards.filter(\.isWrong)
        NavigationStack {
            List {
                Section {
                    NavigationLink { ReviewSession(cards: due) } label: {
                        LabeledContent("今日の復習", value: "\(due.count)枚")
                    }
                    .disabled(due.isEmpty)
                    NavigationLink { QuizSetup() } label: { Label("4択の小テスト", systemImage: "list.bullet.rectangle") }
                        .disabled(cards.count < 4)
                    NavigationLink { ReviewSession(cards: wrong) } label: {
                        LabeledContent("間違えた問題だけ", value: "\(wrong.count)枚")
                    }
                    .disabled(wrong.isEmpty)
                    Stepper("新しいカードは1日\(model.settings.newCards)枚まで", value: $model.settings.newCards, in: 5...100, step: 5)
                } header: {
                    Text("覚える")
                } footer: {
                    Text(cards.isEmpty
                        ? "議事録の重要語句と質疑応答から、一問一答のカードを作ります。議事録ができると、ここに並びます。"
                        : "間違えたカードほど早く、覚えたカードほど後に、また出します。")
                }
                Section("調べる") {
                    NavigationLink { WordBookPage() } label: { Label("英単語帳", systemImage: "character.book.closed") }
                    NavigationLink { AskAllPage() } label: { Label("全部の授業に聞く", systemImage: "questionmark.bubble") }
                    NavigationLink { EmphasisPage() } label: { Label("テストに出る所", systemImage: "exclamationmark.bubble") }
                }
                Section("テスト") {
                    NavigationLink { ExamPrepPage() } label: { Label("テスト対策と勉強の計画", systemImage: "calendar.badge.clock") }
                    ForEach(model.study.data.plans.filter { $0.exam >= today }) { plan in PlanRow(plan: plan, today: today) }
                }
                Section("ふりかえる") {
                    NavigationLink { NewspaperPage() } label: { Label("授業新聞", systemImage: "newspaper") }
                    NavigationLink { WordRankingPage() } label: { Label("よく出た言葉", systemImage: "chart.bar.xaxis") }
                    NavigationLink { StreakPage() } label: { Label("続いた日数", systemImage: "flame") }
                    NavigationLink { TermPage() } label: { Label("学期のふりかえり", systemImage: "flag.checkered") }
                }
                if !model.study.data.results.isEmpty {
                    Section("苦手な科目") { AccuracyChart(results: model.study.data.results).frame(height: 220) }
                }
            }
            .navigationTitle("勉強")
            .task { await model.refreshCards() }
        }
    }
}

/// 一問一答を 1 枚ずつめくる。書いて答えると、AI が見る。
struct ReviewSession: View {
    /// 始めた時のカード。答えたカードは「今日の復習」から外れるので、途中で並びが変わらないように持っておく。
    @State private var cards: [Card]
    @Environment(AppModel.self) private var model
    @State private var index = 0
    @State private var shows = false
    @State private var writes = false
    @State private var answer = ""
    @State private var feedback: String?
    @State private var isGrading = false

    init(cards: [Card]) { _cards = State(initialValue: cards) }

    var body: some View {
        VStack(spacing: 24) {
            if index < cards.count {
                let card = cards[index]
                Text("\(index + 1) / \(cards.count)").foregroundStyle(.secondary)
                Text(card.front).font(.title.bold()).multilineTextAlignment(.center).accessibilityIdentifier("question")
                if writes {
                    TextField("答えを書く", text: $answer, axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder)
                    Button("AI に見てもらう") { grade(card) }.buttonStyle(.bordered).disabled(answer.isEmpty || isGrading)
                    if isGrading { ProgressView() }
                    if let feedback { Text(feedback).padding(12).background(Paper.card, in: .rect(cornerRadius: 10)) }
                }
                if shows {
                    Text(card.back).font(.title2).multilineTextAlignment(.center).padding().background(Paper.card, in: .rect(cornerRadius: 12))
                    if let time = card.time {
                        Button("授業のこの所を聞く", systemImage: "play.circle") { model.play(card.minutesId, from: time) }
                    }
                    HStack(spacing: 12) {
                        ForEach(Card.Grade.allCases, id: \.self) { grade in button(card, grade) }
                    }
                } else {
                    HStack(spacing: 12) {
                        Button("答えを見る") { shows = true }.buttonStyle(.borderedProminent)
                        Toggle("書いて答える", isOn: $writes).toggleStyle(.button).buttonStyle(.bordered)
                    }
                }
            } else {
                ContentUnavailableView("終わりました", systemImage: "checkmark.circle", description: Text("\(cards.count)枚を見ました。"))
            }
        }
        .cardPage()
        .navigationTitle("復習")
    }

    private func button(_ card: Card, _ grade: Card.Grade) -> some View {
        let color: Color = grade == .again ? Color.red : Color.accentColor
        return Button(grade.label) { review(card, grade) }.buttonStyle(.borderedProminent).tint(color)
    }

    private func review(_ card: Card, _ grade: Card.Grade) {
        model.study.answer(card.id, grade, on: Day())
        // 「もう一度」のカードは、終わりにもう一度出す
        if grade == .again { cards.append(card) }
        index += 1
        shows = false
        answer = ""
        feedback = nil
    }

    private func grade(_ card: Card) {
        let asked = index
        isGrading = true
        Task {
            let result: String
            do {
                result = try await model.processor.ask(StudyPrompts.grade(question: card.front, reference: card.back, answer: answer), limit: 300)
            } catch {
                result = error.localizedDescription
            }
            isGrading = false
            // 待たずに次のカードへ進んでいたら、出さない
            guard index == asked else { return }
            feedback = result
            shows = true
        }
    }
}

private extension View {
    /// カードを画面の真ん中に置く。文字を大きくして入りきらない時は、下へ送って読める。
    func cardPage() -> some View {
        ScrollView { padding(32).frame(maxWidth: 720).frame(maxWidth: .infinity) }
            .defaultScrollAnchor(.center, for: .alignment)
            .background(Paper.page)
    }
}

/// どの科目で小テストをするかを選ぶ
private struct QuizSetup: View {
    @Environment(AppModel.self) private var model
    @State private var subject = ""

    var body: some View {
        let pool = model.readableCards
        Form {
            Picker("科目", selection: $subject) {
                Text("全科目").tag("")
                ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
            }
            NavigationLink("10問の小テストを始める") {
                QuizSession(cards: pool.filter { subject.isEmpty || $0.subject == subject }, pool: pool, subject: subject)
            }
        }
        .navigationTitle("4択の小テスト")
    }
}

private struct QuizSession: View {
    let cards: [Card]
    let pool: [Card]
    let subject: String
    @Environment(AppModel.self) private var model
    /// 始めた時に作る。答えるとカードが変わるので、途中で作り直さない。
    @State private var questions: [Quiz.Question]?
    @State private var index = 0
    @State private var chosen: String?
    @State private var correct = 0
    @State private var isSaved = false

    var body: some View {
        let questions = self.questions ?? []
        VStack(spacing: 20) {
            if self.questions == nil {
                ProgressView()
            } else if questions.isEmpty {
                ContentUnavailableView("問題を作れません", systemImage: "list.bullet.rectangle", description: Text("同じ科目のカードが 4 枚より多く要ります。"))
            } else if index < questions.count {
                let question = questions[index]
                Text("\(index + 1) / \(questions.count)").foregroundStyle(.secondary)
                Text(question.card.front).font(.title2.bold()).multilineTextAlignment(.center).accessibilityIdentifier("question")
                ForEach(question.choices, id: \.self) { choice in
                    ChoiceButton(text: choice, verdict: verdict(choice, question)) { choose(choice, question) }
                }
                if chosen != nil {
                    Button("次へ") {
                        index += 1
                        chosen = nil
                        if index == questions.count { save(questions) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView("\(questions.count)問中 \(correct)問 正解", systemImage: "rosette", description: Text("間違えた問題は、「間違えた問題だけ」で、また出ます。"))
            }
        }
        .cardPage()
        .navigationTitle("小テスト")
        .onAppear { if self.questions == nil { self.questions = Quiz.make(from: cards, pool: pool) } }
    }

    private func verdict(_ choice: String, _ question: Quiz.Question) -> ChoiceButton.Verdict? {
        guard let chosen else { return nil }
        if choice == question.answer { return .right }
        return choice == chosen ? .wrong : .other
    }

    private func choose(_ choice: String, _ question: Quiz.Question) {
        guard chosen == nil else { return }
        chosen = choice
        let isRight = choice == question.answer
        if isRight { correct += 1 }
        model.study.answer(question.card.id, isRight ? .good : .again, on: Day())
    }

    private func save(_ questions: [Quiz.Question]) {
        guard !isSaved else { return }
        isSaved = true
        let name = subject.isEmpty ? (questions.first?.card.subject ?? "") : subject
        model.attempt { try model.study.change { $0.results.append(QuizResult(date: Day(), subject: name, total: questions.count, correct: correct)) } }
    }
}

/// 小テストの答えの 1 つ。答えた後は、正しい答えを緑で、間違えて選んだ答えを赤で塗る。
private struct ChoiceButton: View {
    enum Verdict { case right, wrong, other }

    var text: String
    /// 答える前は nil
    var verdict: Verdict?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if verdict == .right { Image(systemName: "checkmark.circle.fill").accessibilityLabel("正解") }
                if verdict == .wrong { Image(systemName: "xmark.circle.fill").accessibilityLabel("間違い") }
                Text(text)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(paper, in: .rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("choice")
    }

    private var ink: Color {
        switch verdict {
        case .right, .wrong: .white
        case .other: .secondary
        case nil: .accentColor
        }
    }

    private var paper: Color {
        switch verdict {
        case .right: Color(red: 0.08, green: 0.45, blue: 0.20)
        case .wrong: Mark.Kind.exam.color
        case .other: Paper.rule.opacity(0.4)
        case nil: Color.accentColor.opacity(0.14)
        }
    }
}

/// 英語の授業に出た単語と意味
private struct WordBookPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let words = model.readableCards.filter(\.isEnglish).sorted { $0.front.lowercased() < $1.front.lowercased() }
        List(words) { card in
            HStack(alignment: .firstTextBaseline) {
                Text(card.front).font(.headline)
                Spacer()
                Text(card.back).foregroundStyle(.secondary)
                if let time = card.time {
                    Button("例文を聞く", systemImage: "play.circle") { model.play(card.minutesId, from: time) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
        }
        .overlay {
            if words.isEmpty {
                ContentUnavailableView("まだありません", systemImage: "character.book.closed", description: Text("英語の議事録の「単語・熟語」から作ります。"))
            }
        }
        .navigationTitle("英単語帳")
    }
}

/// 全部の授業から答えを探して、AI に答えさせる
private struct AskAllPage: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var answer: String?
    @State private var sources: [String] = []
    @State private var isAsking = false

    var body: some View {
        Form {
            Section {
                TextField("例: 先週の理科の宿題は何だった？", text: $question, axis: .vertical)
                Button("聞く", systemImage: "paperplane") { ask() }.disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || isAsking)
                if isAsking { ProgressView() }
            } footer: {
                Text("言葉が多く出てくる授業を 5 つまで選び、その記録だけを AI に読ませます。")
            }
            if let answer {
                Section("答え") { Text(answer).textSelection(.enabled) }
                Section("読ませた授業") { ForEach(sources, id: \.self) { Text($0) } }
            }
        }
        .navigationTitle("全部の授業に聞く")
    }

    private func ask() {
        isAsking = true
        let question = question, all = model.readableMinutes
        Task {
            let chosen = await Task.detached(priority: .userInitiated) { StudyPrompts.lessons(for: question, in: all) }.value
            let passages = chosen.map { minutes -> (lesson: String, lines: [String]) in
                let utterances = model.lessons.transcript(minutes.id)?.utterances ?? []
                let related = StudyPrompts.related(question, in: utterances, limit: 12).map { "[\(Clock.text($0.start))] \($0.text)" }
                return ("\(minutes.date) \(minutes.subject) \(minutes.title)", [String(minutes.body.prefix(1500))] + related)
            }
            sources = passages.map { $0.lesson }
            do {
                answer = try await model.processor.ask(StudyPrompts.askAll(question, passages: passages), limit: 600)
            } catch {
                answer = error.localizedDescription
            }
            isAsking = false
        }
    }
}

/// テスト範囲の授業、用語、問題を 1 か所に集め、テストまでの計画を作る
private struct ExamPrepPage: View {
    @Environment(AppModel.self) private var model
    @State private var subject = ""
    @State private var exam = Day().adding(7).date
    @State private var from = Day().adding(-30).date

    var body: some View {
        let lessons = model.readableMinutes
            .filter { $0.subject == subject && $0.date >= Day(from) && !MinutesDigest.isDigest($0.id) }.sorted { $0.date < $1.date }
        let ids = Set(lessons.map(\.id)), cards = model.readableCards.filter { ids.contains($0.minutesId) }
        Form {
            Section {
                SubjectPicker(subject: $subject)
                DatePicker("テストの日", selection: $exam, displayedComponents: .date)
                DatePicker("範囲の始まり", selection: $from, displayedComponents: .date)
            }
            Section("範囲の授業（\(lessons.count)）") {
                ForEach(lessons) { minutes in
                    Button("\(minutes.date.label) \(minutes.title)") { model.open(minutes.id) }
                }
            }
            Section("覚えること（\(cards.count)）") {
                NavigationLink("範囲のカードで復習する") { ReviewSession(cards: cards) }.disabled(cards.isEmpty)
                NavigationLink("範囲で 4 択の小テスト") {
                    QuizSession(cards: cards, pool: model.readableCards, subject: subject)
                }
                .disabled(cards.count < 4)
                ForEach(cards.prefix(30)) { card in LabeledContent(card.front, value: card.back) }
            }
            Section {
                Button("テストまでの計画を作る", systemImage: "calendar.badge.plus") {
                    let plan = StudyPlanner.plan(subject: subject, exam: Day(exam), from: Day(), minutes: lessons)
                    model.attempt { try model.study.change { $0.plans.append(plan) } }
                }
                .disabled(lessons.isEmpty || Day().days(until: Day(exam)) < 1)
            } footer: {
                Text("テストの前の日までに、範囲の授業を 1 日ずつ割り振り、前の日に全体を見直します。「勉強」と「今日」に出ます。")
            }
        }
        .navigationTitle("テスト対策")
        .onAppear { if subject.isEmpty { subject = model.settings.subjects.first ?? "" } }
    }
}

/// 計画の、今日の分
private struct PlanRow: View {
    let plan: StudyPlan
    let today: Day
    @Environment(AppModel.self) private var model

    var body: some View {
        let step = plan.steps.firstIndex { $0.day == today }
        VStack(alignment: .leading, spacing: 6) {
            Text("\(plan.subject)のテスト（\(plan.exam.label)）まで、あと\(today.days(until: plan.exam))日").font(.headline)
            if let step {
                ForEach(plan.steps[step].minutes, id: \.self) { id in
                    Button(model.library.minutes[id].map { model.title(of: $0) } ?? "議事録") { model.open(id) }
                }
                Toggle("今日の分が終わった", isOn: Binding(get: { plan.steps[step].done }, set: { done in
                    model.attempt { try model.study.change { data in
                        if let index = data.plans.firstIndex(where: { $0.id == plan.id }) { data.plans[index].steps[step].done = done }
                    } }
                }))
            } else {
                Text("今日の分はありません。").foregroundStyle(.secondary)
            }
        }
        .swipeActions {
            Button("消す", role: .destructive) { model.attempt { try model.study.change { $0.plans.removeAll { $0.id == plan.id } } } }
        }
    }
}

/// 科目ごとの、小テストで正しく答えた割合
private struct AccuracyChart: View {
    let results: [QuizResult]

    var body: some View {
        Chart(Quiz.accuracy(results)) { item in
            BarMark(x: .value("正しく答えた割合", item.ratio * 100), y: .value("科目", item.subject))
                .annotation(position: .trailing) { Text("\(Int(item.ratio * 100))%").font(.caption) }
        }
        .chartXScale(domain: 0...100)
        .accessibilityLabel("科目ごとの正しく答えた割合")
    }
}

/// この授業について AI に聞く
struct AskSheet: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var talk: [(question: String, answer: String)] = []
    @State private var isAsking = false

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Array(talk.enumerated()), id: \.offset) { _, turn in
                    Section {
                        Text(turn.question).font(.headline)
                        Text(turn.answer).textSelection(.enabled)
                    }
                }
                Section {
                    TextField("質問を書く", text: $question, axis: .vertical)
                    Button("聞く", systemImage: "paperplane") { ask() }.disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || isAsking)
                    if isAsking { ProgressView() }
                } footer: {
                    Text("この授業の議事録と文字起こしだけを読んで答えます。")
                }
            }
            .navigationTitle("この授業に質問する")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
    }

    private func ask() {
        guard let minutes = model.library.minutes[id] else { return }
        let asked = question
        question = ""
        isAsking = true
        let prompt = StudyPrompts.ask(asked, minutes: minutes, utterances: model.lessons.transcript(id)?.utterances ?? [])
        Task {
            let answer: String
            do { answer = try await model.processor.ask(prompt, limit: 500) } catch { answer = error.localizedDescription }
            talk.append((asked, answer))
            isAsking = false
        }
    }
}

/// 1 行を、やさしく、またはくわしく言いかえさせる
struct ExplainSheet: View {
    let line: String
    let subject: String
    let easier: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var answer: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("議事録の行") { Text(NoteLine(line).plain) }
                Section(easier ? "やさしく言いかえると" : "くわしく説明すると") {
                    if let answer { Text(answer).textSelection(.enabled) } else { ProgressView() }
                }
            }
            .navigationTitle(easier ? "やさしく言いかえる" : "くわしく説明する")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
            .task {
                do {
                    answer = try await model.processor.ask(StudyPrompts.explain(NoteLine(line).text, subject: subject, easier: easier), limit: 500)
                } catch {
                    answer = error.localizedDescription
                }
            }
        }
    }
}
