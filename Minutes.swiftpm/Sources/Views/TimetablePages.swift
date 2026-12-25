import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import PhotosUI
import SwiftUI
import UIKit

/// 時間割。A 週と B 週、先生と教室、短縮授業などの特別な日、休み、写真からの登録。
struct TimetableEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isWeekB = false
    /// 科目を選んでいるコマ
    @State private var choosing: String?
    @State private var detail: Cell?
    @State private var addsSpecial = false
    @State private var addsVacation = false
    @State private var photo: PhotosPickerItem?
    @State private var takesPhoto = false
    @State private var readTable: [Int: [Int: String]]?
    @State private var isReading = false
    /// 月曜から土曜
    private let weekdays = [2, 3, 4, 5, 6, 7]

    struct Cell: Identifiable {
        var weekday: Int
        var period: Int
        var id: String { Timetable.key(weekday, period) }
    }

    var body: some View {
        @Bindable var model = model
        let timetable = model.settings.timetable, periods = timetable.periods
        LookForm {
            Section {
                if timetable.alternate != nil {
                    Picker("週", selection: $isWeekB) {
                        Text("A 週").tag(false)
                        Text("B 週").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        ForEach(weekdays, id: \.self) { Text(Day.weekdayNames[$0 - 1]).font(.look(.headline)).frame(maxWidth: .infinity) }
                            .accessibilityHidden(true)
                    }
                    ForEach(periods) { period in
                        GridRow {
                            Text(String(period.number)).font(.look(.headline)).accessibilityHidden(true)
                            ForEach(weekdays, id: \.self) { cell(weekday: $0, period: period.number) }
                        }
                    }
                }
                .buttonStyle(.borderless)
                Toggle("A 週と B 週で時間割が違う", isOn: Binding(get: { timetable.alternate != nil }, set: { setWeeks($0) }))
            } footer: {
                Group {
                    if timetable.alternate != nil { Text(timetable.isWeekB(Day()) ? "今週はB 週です。" : "今週はA 週です。") }
                }
                .lookFoot()
            }
            Section {
                PhotosPicker(selection: $photo, matching: .images) { LookLabel("時間割の写真から登録する", icon: "photo") }
                if CameraPicker.isAvailable { IconButton("写真を撮って登録する", icon: "camera") { takesPhoto = true } }
                if isReading { Working(label: "写真の文字を読んでいます") }
            } footer: {
                Text("配られた時間割の紙を写すと、曜日と時限の見出しから表を読み取ります。登録する前に確かめられます。").lookFoot()
            }
            LookSection("時間") {
                ForEach($model.settings.timetable.periods) { $period in
                    HStack {
                        Text("\(period.number)時間目")
                        Spacer()
                        TimePicker(name: "始まり", minutes: $period.start)
                        Text("–").accessibilityHidden(true)
                        TimePicker(name: "終わり", minutes: $period.end)
                    }
                }
                LookStepper("1日\(periods.count)時間", value: Binding(get: { periods.count }, set: setCount), in: 1...10)
            }
            SpecialDays(adds: $addsSpecial)
            Vacations(adds: $addsVacation)
        }
        .navigationTitle("時間割")
        .sheet(item: $detail) { DetailEditor(cell: $0) }
        .sheet(isPresented: $addsSpecial) { SpecialDayEditor() }
        .sheet(isPresented: $addsVacation) { VacationEditor() }
        .sheet(isPresented: $takesPhoto) { CameraPicker { taken($0) }.ignoresSafeArea() }
        .sheet(item: readResult) { ReadPreview(table: $0.table) }
        .onChange(of: photo) { readPicked() }
    }

    private var readResult: Binding<ReadTable?> {
        Binding(get: { readTable.map { ReadTable(table: $0) } }, set: { readTable = $0?.table })
    }

    private func taken(_ image: UIImage?) {
        takesPhoto = false
        if let image { readPhoto(image) }
    }

    private func readPicked() {
        guard let photo else { return }
        self.photo = nil
        Task {
            if let data = try? await photo.loadTransferable(type: Data.self), let image = UIImage(data: data) { readPhoto(image) }
        }
    }

    private func cell(weekday: Int, period: Int) -> some View {
        let subject = model.settings.timetable.subject(weekday: weekday, period: period, isWeekB: isWeekB)
        let detail = model.settings.timetable.details?[Timetable.key(weekday, period)]
        let color = SubjectLabel.color(of: subject, in: model.settings.templates)
        let cell = Cell(weekday: weekday, period: period)
        // コマの数だけ Menu を並べると、画面を開くのが遅くなる
        return Button { choosing = cell.id } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    // 文字を大きくしている時は、科目の名前が入りきるように、絵を出さない
                    if let icon = subject.isEmpty || typeSize.isAccessibilitySize ? nil : SubjectLabel.icon(of: subject, in: model.settings.templates) {
                        Image(systemName: icon).imageScale(.small).foregroundStyle(color)
                    }
                    Text(subject.isEmpty ? "–" : subject).lineCap(1).minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.6).multilineTextAlignment(.center)
                }
                if let room = detail?.room, !room.isEmpty { Text(room).font(.look(.caption2)).lookFaint().lineCap(1) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(subject.isEmpty ? Paper.rule.opacity(0.3) : color.opacity(0.2), in: .rect(cornerRadius: 8))
        }
        .tint(Paper.ink)
        .accessibilityLabel("\(Day.weekdayNames[weekday - 1])曜 \(period)時間目、\(subject.isEmpty ? "なし" : subject)")
        .confirmationDialog(
            "\(Day.weekdayNames[weekday - 1])曜 \(period)時間目", isPresented: Binding(get: { choosing == cell.id }, set: { if !$0 { choosing = nil } }),
            titleVisibility: .visible
        ) {
            ForEach(model.settings.subjects, id: \.self) { name in
                Button(name) { model.settings.timetable.setSubject(name, weekday: weekday, period: period, isWeekB: isWeekB) }
            }
            Button("なし") { model.settings.timetable.setSubject("", weekday: weekday, period: period, isWeekB: isWeekB) }
            Button("先生と教室…") { self.detail = cell }
        }
    }

    private func setWeeks(_ isOn: Bool) {
        if isOn {
            model.settings.timetable.alternate = model.settings.timetable.subjects
            model.settings.timetable.anchor = Timetable.monday(of: Day())
        } else {
            model.settings.timetable.alternate = nil
            isWeekB = false
        }
    }

    private func setCount(_ count: Int) {
        var periods = model.settings.timetable.periods
        while periods.count > count { periods.removeLast() }
        while periods.count < count {
            let start = min((periods.last?.end ?? 520) + 10, 23 * 60)
            periods.append(.init(number: periods.count + 1, start: start, end: min(start + 50, 24 * 60 - 1)))
        }
        model.settings.timetable.periods = periods
    }

    private func readPhoto(_ image: UIImage) {
        isReading = true
        Task {
            do {
                let pieces = try await PhotoText.pieces(in: image)
                let table = TimetableReader.read(pieces, subjects: model.settings.subjects)
                if table.isEmpty { model.trouble = Trouble("写真から、曜日と時限の見出しを見つけられませんでした。表全体が写るように撮ってください。") } else { readTable = table }
            } catch {
                model.report(error)
            }
            isReading = false
        }
    }
}

/// 短縮授業と行事の日の一覧
private struct SpecialDays: View {
    @Binding var adds: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            ForEach(model.settings.timetable.specials ?? []) { special in LabeledContent(special.day.label, value: summary(special)) }
                .onDelete { model.settings.timetable.specials?.remove(atOffsets: $0) }
            IconButton("特別な日を足す", icon: "plus") { adds = true }
        } header: {
            LookCaption("短縮授業と行事")
        } footer: {
            Text("その日だけ、授業の時間を短くしたり、授業をなしにしたりします。").lookFoot()
        }
    }

    private func summary(_ special: Timetable.SpecialDay) -> String {
        special.periods.isEmpty ? "授業なし（\(special.note)）" : "\(special.note) \(special.periods.count)時間"
    }
}

/// 祝日と、長い休みの一覧
private struct Vacations: View {
    @Binding var adds: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("祝日は授業を出さない", isOn: skipsHolidays)
            ForEach(model.settings.timetable.vacations ?? []) { vacation in
                LabeledContent(vacation.name, value: "\(vacation.start.label)〜\(vacation.end.label)")
            }
            .onDelete { model.settings.timetable.vacations?.remove(atOffsets: $0) }
            IconButton("長い休みを足す", icon: "plus") { adds = true }
        } header: {
            LookCaption("休み")
        } footer: {
            Text("祝日（振替休日も）と、夏休みなどの休みの日は、「今日」に授業を出さず、録音するかも聞きません。").lookFoot()
        }
    }

    private var skipsHolidays: Binding<Bool> {
        Binding(get: { model.settings.timetable.keepsHolidays != true }, set: { model.settings.timetable.keepsHolidays = $0 ? nil : true })
    }
}

private struct ReadTable: Identifiable {
    var table: [Int: [Int: String]]
    var id: Int { table.count }
}

/// 写真から読んだ時間割を確かめて登録する
private struct ReadPreview: View {
    let table: [Int: [Int: String]]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let periods = Set(table.values.flatMap(\.keys)).sorted(), weekdays = table.keys.sorted()
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        ForEach(weekdays, id: \.self) { Text(Day.weekdayNames[$0 - 1]).font(.look(.headline)) }
                    }
                    ForEach(periods, id: \.self) { period in
                        GridRow {
                            Text(String(period)).font(.look(.headline))
                            ForEach(weekdays, id: \.self) { weekday in cell(table[weekday]?[period]) }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("読み取った時間割")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("登録する") {
                        apply()
                        dismiss()
                    }
                }
            }
        }
    }

    private func cell(_ subject: String?) -> some View {
        Text(subject ?? "–").frame(minWidth: 80, minHeight: 36).background(Paper.rule.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    /// 知らない科目は、科目の一覧にも足す
    private func apply() {
        for (weekday, periods) in table {
            for (period, subject) in periods {
                if !model.settings.subjects.contains(subject) { model.settings.templates.append(SubjectTemplate(subject: subject, sections: ["重要語句"])) }
                model.settings.timetable[weekday, period] = subject
            }
        }
    }
}

/// 先生の名前と教室
private struct DetailEditor: View {
    let cell: TimetableEditor.Cell
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var detail = Timetable.Detail()

    var body: some View {
        NavigationStack {
            LookForm {
                TextField("先生の名前", text: $detail.teacher)
                TextField("教室", text: $detail.room)
            }
            .navigationTitle("\(Day.weekdayNames[cell.weekday - 1])曜 \(cell.period)時間目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var details = model.settings.timetable.details ?? [:]
                        details[cell.id] = detail.teacher.isEmpty && detail.room.isEmpty ? nil : detail
                        model.settings.timetable.details = details
                        dismiss()
                    }
                    .saves()
                }
            }
            .onAppear { detail = model.settings.timetable.details?[cell.id] ?? Timetable.Detail() }
        }
    }
}

/// 短縮授業や行事の日
private struct SpecialDayEditor: View {
    enum Kind: String, CaseIterable, Identifiable {
        case free = "授業なし", short = "短縮授業"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var kind = Kind.short
    @State private var note = "短縮授業"
    @State private var length = 40
    @State private var start = 8 * 60 + 50

    var body: some View {
        NavigationStack {
            LookForm {
                DatePicker("日", selection: $date, displayedComponents: .date)
                Picker("その日", selection: $kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                TextField("メモ（例: 午後は学年集会）", text: $note)
                if kind == .short {
                    LookStepper("1コマ\(length)分", value: $length, in: 20...60, step: 5)
                    HStack {
                        Text("1時間目の始まり")
                        Spacer()
                        TimePicker(name: "始まり", minutes: $start)
                    }
                }
            }
            .navigationTitle("特別な日を足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("足す") {
                        add()
                        dismiss()
                    }
                }
            }
        }
    }
}

extension SpecialDayEditor {
    private func add() {
        var periods: [Timetable.Period] = []
        if kind == .short {
            for index in 0..<model.settings.timetable.periods.count {
                let begin: Int = start + index * (length + 10)
                periods.append(Timetable.Period(number: index + 1, start: begin, end: begin + length))
            }
        }
        let day = Day(date)
        var specials = model.settings.timetable.specials ?? []
        specials.removeAll { $0.day == day }
        specials.append(Timetable.SpecialDay(day: day, note: note, periods: periods))
        model.settings.timetable.specials = specials.sorted { $0.day < $1.day }
    }
}

/// 夏休みなどの長い休み
private struct VacationEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = "夏休み"
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(30 * 86_400)

    var body: some View {
        NavigationStack {
            LookForm {
                TextField("名前", text: $name)
                DatePicker("始まり", selection: $start, displayedComponents: .date)
                DatePicker("終わり", selection: $end, in: start..., displayedComponents: .date)
            }
            .navigationTitle("長い休みを足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("足す") {
                        var vacations = model.settings.timetable.vacations ?? []
                        vacations.append(Timetable.Vacation(name: name.isEmpty ? "休み" : name, start: Day(start), end: Day(end)))
                        model.settings.timetable.vacations = vacations.sorted { $0.start < $1.start }
                        dismiss()
                    }
                }
            }
        }
    }
}
