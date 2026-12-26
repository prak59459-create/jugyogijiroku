import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 声で話している人を見分ける設定と、先生ごとに覚えた声と言葉
struct TeachersPage: View {
    @Environment(AppModel.self) private var model
    @State private var forgetting: String?

    var body: some View {
        @Bindable var model = model
        let book = model.teachers.book
        LookForm {
            Section {
                Toggle("声で、先生と生徒を見分ける", isOn: $model.settings.tellsVoices)
            } footer: {
                Text("文字起こしの後に、声の違いから、先生と生徒1、生徒2…に分けます。「はい」のような短い声は、間違えることがあります。文字起こしのモデルでもう一度聞く時は、先生の声だけを追うので、まわりの話し声が混じりにくくなります。").lookFoot()
            }
            if book.teachers.isEmpty {
                Section {
                    Text("まだ覚えていません").lookFaint()
                } header: {
                    LookCaption("覚えた先生")
                }
            }
            ForEach(book.teachers.keys.sorted(), id: \.self) { teacher in section(teacher, in: book) }
            Section {
                NavigationLink("時間割に先生の名前を入れる", value: SettingsPage.timetable)
            } footer: {
                Text("先生の名前があれば先生ごとに、なければ科目ごとに覚えます。授業を重ねるほど、先生の声を、ほかの人の声や話し声から聞き分けやすくなります。よく使う言葉は、聞き取る時の手がかりにします。声と言葉は、このiPadの中だけに置き、保存先にもサーバーにも送りません。").lookFoot()
            }
        }
        .navigationTitle("先生の声と言葉")
        .alert("覚えた声と言葉を忘れますか？", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), presenting: forgetting) { teacher in
            Button("忘れる", role: .destructive) { model.attempt { try model.teachers.change { $0.forget(teacher: teacher) } } }
            Button("やめる", role: .cancel) {}
        } message: { teacher in
            Text("「\(teacher)」の分だけを消します。文字起こしは変わりません。")
        }
    }

    private func section(_ teacher: String, in book: TeacherBook) -> some View {
        let words = book.words(of: teacher)
        return LookSection(teacher) {
            LabeledContent("覚えた授業", value: "\(book.teachers[teacher]?.count ?? 0)回分")
            LabeledContent("声", value: book.voice(of: teacher) == nil ? "まだ" : "覚えています")
            if !words.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("よく使う言葉")
                    Text(words.joined(separator: "、")).font(.look(.subheadline)).lookFaint()
                }
            }
            Button("忘れる", role: .destructive) { forgetting = teacher }
        }
    }
}
