import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 議事録を渡す（PDF、Markdown、Word、休んだ人用、授業ごと、カード）、印刷する
struct ShareSheet: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind = ExportKind.pdf
    @State private var hidesNames = true
    @State private var includesAudio = true
    @State private var file: URL?
    @State private var isMaking = false
    @State private var problem: String?
    @State private var copied = false

    private struct Choice: Equatable {
        var kind: ExportKind
        var hidesNames: Bool
        var includesAudio: Bool
        var options: PrintOptions
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            LookForm {
                LookSection("形") {
                    Picker("形", selection: $kind) {
                        ForEach(kinds) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    if kind.canHideNames {
                        Toggle("人の名前を伏せる", isOn: $hidesNames)
                    }
                    if isPrintable {
                        Picker("紙", selection: $model.settings.paper) {
                            ForEach(PaperSize.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Picker("線", selection: $model.settings.ruling) {
                            ForEach(Ruling.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Toggle("ルーズリーフの穴をよける", isOn: $model.settings.leavesHoles)
                    }
                    if kind == .lesson, model.lessons.audioURL(id) != nil {
                        Toggle("録音も入れる", isOn: $includesAudio)
                    }
                } footer: {
                    Text(footer).lookFoot()
                }
                Section {
                    if let file {
                        ShareLink(item: file) {
                            LookLabel("渡す（AirDrop、メッセージ、ファイルなど）", icon: "square.and.arrow.up")
                        }
                    } else {
                        makeButton
                    }
                    if isPrintable {
                        IconButton("印刷する", icon: "printer") {
                            model.printMinutes(id, absent: kind == .absent, hidesNames: hidesNames)
                        }
                    }
                    if let problem { Text(problem).foregroundStyle(Paper.record) }
                }
                if model.library.minutes[id] != nil {
                    Section {
                        copyButton
                    } footer: {
                        Text("ChatGPT などのチャットに貼ると、名前を伏せた議事録について質問できます。").lookFoot()
                    }
                    if model.isPaired { ClassPageSection(id: id) }
                }
            }
            .onChange(of: choice) {
                file = nil
                problem = nil
            }
            .onAppear {
                if !kinds.contains(kind) { kind = kinds.first ?? .lesson }
            }
            .navigationTitle("渡す・印刷する")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } }
            }
        }
    }

    private var isPrintable: Bool { kind == .pdf || kind == .absent }

    private var makeButton: some View {
        Button {
            make()
        } label: {
            HStack {
                LookLabel("ファイルを作る", icon: "doc.badge.plus")
                if isMaking {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isMaking)
    }

    private var copyButton: some View {
        let title: String = copied ? "コピーしました" : "AI に貼る文をコピー"
        let symbol: String = copied ? "checkmark" : "doc.on.clipboard"
        return Button(title, systemImage: symbol) { copyForAI() }
    }

    private var choice: Choice {
        Choice(kind: kind, hidesNames: hidesNames, includesAudio: includesAudio, options: model.printOptions)
    }

    private var kinds: [ExportKind] {
        let hasMinutes = model.library.minutes[id] != nil
        let hasCards = model.study.data.cards.values.contains { $0.minutesId == id }
        return ExportKind.allCases.filter { kind in
            switch kind {
            case .lesson: true
            case .cards: hasCards
            default: hasMinutes
            }
        }
    }

    private var footer: String {
        switch kind {
        case .pdf: "左に余白の線、罫線のある紙のように作ります。"
        case .absent: "要点、宿題、次回と持ち物、テスト範囲だけを 1 枚にします。"
        case .markdown: "メモのアプリなどで開けます。"
        case .word: "Word や Pages で開けます。"
        case .lesson: "受け取った人は、このアプリの「今日」の「受け取った授業を開く」で開きます。"
        case .cards: "Anki の「読み込む」で、問い・答え・科目のタグとして入ります。"
        }
    }

    private func copyForAI() {
        guard let minutes = model.library.minutes[id] else { return }
        model.attempt { try model.library.updateNames { $0.detect(in: minutes.body) } }
        UIPasteboard.general.string = AIPaste.text(minutes, names: model.library.names)
        copied = true
    }

    private func make() {
        isMaking = true
        problem = nil
        Task {
            do {
                file = try await model.exportFile(kind, for: id, hidesNames: hidesNames, includesAudio: includesAudio)
            } catch {
                problem = error.localizedDescription
            }
            isMaking = false
        }
    }
}

/// ほかの iPad から AirDrop などで受け取った授業を開く
public struct PackageImportButton: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @State private var isPicking = false

    public var body: some View {
        IconButton("受け取った授業を開く", icon: "shippingbox") { isPicking = true }
            .buttonStyle(.look)
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.zip], allowsMultipleSelection: true) { result in
                model.attempt {
                    var count = 0
                    for url in try result.get() {
                        _ = try model.importPackage(url)
                        count += 1
                    }
                    model.trouble = Trouble("授業を\(count)つ入れました。「議事録」の一覧にあります。")
                }
            }
    }
}

/// クラスに見せるページ。パスワードを知っている人だけが、ブラウザで読める。
private struct ClassPageSection: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var password = ClassPageSection.newPassword()
    @State private var days = 14
    @State private var page: URL?
    @State private var isMaking = false
    @State private var problem: String?

    var body: some View {
        Section {
            if let page {
                ShareLink(item: page, message: Text("パスワード: \(password)")) {
                    LookLabel("ページを渡す", icon: "link")
                }
                LabeledContent("パスワード") { Text(password).textSelection(.enabled) }
                Text(page.absoluteString).font(.look(.footnote)).textSelection(.enabled)
            } else {
                LabeledContent("パスワード") {
                    TextField("パスワード", text: $password).multilineTextAlignment(.trailing).autocorrectionDisabled()
                }
                Picker("見られる期間", selection: $days) {
                    Text("1 週間").tag(7)
                    Text("2 週間").tag(14)
                    Text("1 か月").tag(30)
                    Text("学期の間（120 日）").tag(120)
                }
                Button {
                    make()
                } label: {
                    HStack {
                        LookLabel("ページを作る", icon: "globe")
                        if isMaking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isMaking || password.count < 4)
            }
            if let problem { Text(problem).foregroundStyle(Paper.record) }
        } header: {
            LookCaption("クラスに見せるページ")
        } footer: {
            Text("議事録だけを、名前を伏せてサーバーに置きます。パスワードを知っている人だけが読めます。期間が過ぎると消えます。").lookFoot()
        }
    }

    private static func newPassword() -> String {
        String((0..<6).map { _ in "23456789abcdefghjkmnpqrstuvwxyz".randomElement() ?? Character("x") })
    }

    private func make() {
        isMaking = true
        problem = nil
        Task {
            do {
                page = try await model.shareToClass(id, password: password, days: days)
            } catch {
                problem = error.localizedDescription
            }
            isMaking = false
        }
    }
}
