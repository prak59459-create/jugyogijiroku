import Foundation
import MinutesCore
import PDFKit
import UIKit

extension AppModel {
    /// 写真を付ける。撮った時刻が録音の間なら、その時刻に置く。写真の文字は後から読む。
    public func attachPhoto(_ data: Data, to id: String, time: Double? = nil) {
        let lesson = lessons.lessons[id]
        let taken = PhotoDate.taken(data)
        let when = time ?? taken.flatMap { date in lesson.flatMap { PhotoDate.time(of: date, start: $0.startedAt, duration: $0.duration) } }
        guard let image = UIImage(data: data) else { return trouble = Trouble("写真を読めませんでした。") }
        // 大きな写真は、文字が読める大きさまで小さくして保存する
        let longest = max(image.size.width, image.size.height), scale = min(1, 2400 / max(longest, 1))
        let small = scale < 1 ? image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image : image
        guard let jpeg = small.jpegData(compressionQuality: 0.8) else { return }
        attempt {
            let item = try attachments.add(jpeg, kind: .photo, extension: "jpg", to: id, time: when)
            readText(of: small, into: item, of: id)
        }
    }

    /// プリントや教科書の PDF、画像のファイルを付ける
    public func attachFile(_ url: URL, to id: String) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return trouble = Trouble("ファイルを読めませんでした。") }
        let name = url.deletingPathExtension().lastPathComponent
        if url.pathExtension.lowercased() == "pdf" {
            attempt {
                var item = try attachments.add(data, kind: .pdf, extension: "pdf", to: id, time: nil, title: name)
                // PDF の中の文字。検索と、議事録づくりに使う。
                item.text = String((PDFDocument(data: data)?.string ?? "").prefix(20_000))
                try attachments.update(item, in: id)
            }
        } else {
            attachPhoto(data, to: id)
        }
    }

    /// 手書きを保存し、文字にしておく
    public func saveDrawing(_ data: Data, width: Double, image: UIImage?, for id: String) {
        attempt {
            let item = try attachments.saveDrawing(data, width: width, for: id)
            if let image { readText(of: image, into: item, of: id) }
        }
    }

    private func readText(of image: UIImage, into item: Attachment, of id: String) {
        Task {
            guard let text = try? await PhotoText.text(in: image) else { return }
            guard var latest = attachments.items[id]?.first(where: { $0.id == item.id }), latest.text != text else { return }
            latest.text = text
            attempt { try attachments.update(latest, in: id) }
        }
    }
}
