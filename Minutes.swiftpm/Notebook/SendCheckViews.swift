import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 外の AI に送る文を見せて、伏せていない名前がないかを確かめるボタン
struct SendCheckButton: View {
    let id: String
    var title: String
    @State private var isShown = false

    var body: some View {
        Button(title, systemImage: "eye") { isShown = true }
            .sheet(isPresented: $isShown) { SendCheckSheet(id: id) }
    }
}

/// 送る文（名前は伏せた後）を見て、残っている名前を伏せてから送る
struct SendCheckSheet: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [String] = []
    @State private var found: [NameHunter.Finding] = []
    @State private var word = ""
    @State private var problem: String?
    /// 名前ではないと分かっている言葉。改行で区切る。
    @AppStorage("notNames") private var notNames = ""

    var body: some View {
        NavigationStack {
            LookList {
                Section {
                    ForEach(found) { item in
                        HStack(spacing: 14) {
                            Text(item.name).font(.look(.headline))
                            Text("\(item.count)回").lookFaint()
                            Spacer(minLength: 0)
                            Button("名前ではない") { ignore(item.name) }.buttonStyle(.look)
                            Button("伏せる") { hide(item.name) }.buttonStyle(.lookMain)
                        }
                    }
                    HStack {
                        TextField("ほかに伏せる言葉", text: $word).onSubmit { hide(word) }
                        Button("伏せる") { hide(word) }.disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    LookCaption(found.isEmpty ? "残っている名前は見つかりませんでした" : "名前かもしれない言葉")
                } footer: {
                    Text("下の文を見て、名前が残っていれば伏せてください。伏せた言葉は［名前1］のようになり、届いた議事録では元に戻ります。").lookFoot()
                }
                LookSection("送る文") {
                    if let problem { Text(problem).foregroundStyle(Paper.record) }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(marked(line)).font(.look(.callout)).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("送る前に確かめる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("後で") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("この文を送る") {
                        model.processor.approve(id)
                        dismiss()
                    }
                    .disabled(lines.isEmpty)
                }
            }
        }
        .task { load() }
    }

    private var ignored: Set<String> { Set(notNames.components(separatedBy: "\n")) }

    private func load() {
        do {
            let text = try model.processor.outsideText(id)
            lines = text.components(separatedBy: "\n").filter { !$0.isEmpty }
            found = NameHunter.leftovers(in: text, ignoring: ignored)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func hide(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        model.attempt { try model.library.updateNames { $0.add(name) } }
        word = ""
        load()
    }

    private func ignore(_ name: String) {
        notNames = (Array(ignored).filter { !$0.isEmpty } + [name]).sorted().joined(separator: "\n")
        load()
    }

    /// 名前かもしれない所に色を付ける
    private func marked(_ line: String) -> AttributedString {
        var result = AttributedString(line)
        for range in NameHunter.ranges(of: found.map(\.name), in: line) {
            guard let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[lower..<upper].backgroundColor = Paper.named("orange").opacity(0.35)
        }
        return result
    }
}
