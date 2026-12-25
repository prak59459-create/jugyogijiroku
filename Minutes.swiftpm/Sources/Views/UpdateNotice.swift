import MinutesCore
import MinutesEngine
import MinutesModel
import MinutesNotebook
import SwiftUI
import UniformTypeIdentifiers

/// 新しい版が出た時に、変わったファイルだけを、この iPad の Minutes.swiftpm に入れる
struct UpdateNotice: View {
    var update: AppVersion
    @Environment(AppModel.self) private var model
    @State private var isPicking = false
    /// 受け取った割合。入れている間だけある。
    @State private var progress: Double?
    /// 入れ終わった時の、変えたファイルの数
    @State private var count: Int?

    var body: some View {
        if let count {
            Notice(icon: "checkmark.circle", title: "新しい版を入れました", message: done(count)) {
                Button("わかりました") { model.skipUpdate() }.buttonStyle(.bordered)
            }
        } else {
            Notice(icon: "arrow.up.circle", title: "新しい版が出ています", message: news) {
                if let progress {
                    ProgressView(value: progress)
                } else {
                    Button("新しい版を入れる") { isPicking = true }.buttonStyle(.borderedProminent)
                    Link("zip で取る", destination: AppVersion.zip).buttonStyle(.bordered)
                    Button("後で") { model.skipUpdate() }.buttonStyle(.bordered)
                }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: UpdateNotice.types) { install($0) }
        }
    }

    /// .swiftpm は、フォルダに見える時も、1 つのファイルに見える時もある
    private static let types: [UTType] = [UTType(filenameExtension: "swiftpm", conformingTo: .package) ?? .package, .package, .folder, .item]

    private var news: String {
        let changes: String = update.changes.map { "・\($0)" }.joined(separator: "\n")
        return changes + "\n「新しい版を入れる」を押し、Swift Playground で開いている Minutes.swiftpm を選びます。変わったファイルだけを入れかえるので、次のビルドが早く終わります。自分で書きかえた所は、元に戻ります。"
    }

    private func done(_ count: Int) -> String {
        let changed: String = count == 0 ? "もう入っていました。" : "\(count) 個のファイルを入れかえました。"
        return changed + "Swift Playground で Minutes を閉じて、もう一度開き、▶︎ を押してください。"
    }

    private func install(_ picked: Result<URL, any Error>) {
        progress = 0
        Task {
            do {
                count = try await AppUpdate.install(in: picked.get()) { share in
                    // 失敗した後に、遅れて届くことがある
                    Task { @MainActor in if progress != nil { progress = share } }
                }
            } catch {
                model.report(error)
            }
            progress = nil
        }
    }
}
