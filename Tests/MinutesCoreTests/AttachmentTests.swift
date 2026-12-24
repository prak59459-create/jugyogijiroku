import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import MinutesCore

/// 板書やプリントの写真、PDF、手書き
@Suite struct AttachmentTests {
    @Test func writesBoardLinesInTimeOrder() {
        let items = [
            Attachment(kind: .pdf, file: "a.pdf", time: nil, text: "教科書 98ページ\n光の屈折", title: "プリント1"),
            Attachment(kind: .photo, file: "b.jpg", time: 754, text: "入射角 > 屈折角\n（水→空気は逆）"),
            Attachment(kind: .photo, file: "c.jpg", time: 120, text: ""),
            Attachment(kind: .drawing, file: "d.drawing", text: "焦点を覚える", title: "手書き"),
        ]
        let lines = AttachmentText.lines(items)
        #expect(lines == ["- [12:34] 板書: 入射角 > 屈折角 （水→空気は逆）", "- プリント「プリント1」: 教科書 98ページ 光の屈折", "- 手書きのメモ: 焦点を覚える"])
        #expect(AttachmentText.lines(items, limit: 60).count == 1)
        #expect(AttachmentText.searchable(items).contains("屈折角"))
    }

    @Test func placesPhotosInTranscript() {
        let utterances = [Utterance(start: 0, end: 5, text: "はじめ"), Utterance(start: 100, end: 110, text: "次"), Utterance(start: 200, end: 210, text: "最後")]
        let photo = Attachment(kind: .photo, file: "a.jpg", time: 150), early = Attachment(kind: .photo, file: "b.jpg", time: 0)
        let placed = AttachmentText.place([photo, early, Attachment(kind: .photo, file: "c.jpg")], after: utterances)
        #expect(placed[utterances[1].id]?.map(\.file) == ["a.jpg"] && placed[utterances[0].id]?.map(\.file) == ["b.jpg"])
        #expect(placed.values.flatMap { $0 }.count == 2)
    }

    @Test func readsPhotoDate() throws {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil))
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let exif = [kCGImagePropertyExifDateTimeOriginal as String: "2027:04:12 10:31:05"]
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyExifDictionary as String: exif] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let taken = try #require(PhotoDate.taken(data as Data))
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: taken)
        #expect(parts.year == 2027 && parts.month == 4 && parts.day == 12 && parts.hour == 10 && parts.minute == 31 && parts.second == 5)
        let start = taken.addingTimeInterval(-600)
        #expect(PhotoDate.time(of: taken, start: start, duration: 3000) == 600)
        // 録音が終わってすぐに撮った写真は、終わりの所に置く。ずっと後なら置かない。
        #expect(PhotoDate.time(of: taken, start: start, duration: 100) == 100)
        #expect(PhotoDate.time(of: taken, start: taken.addingTimeInterval(-2000), duration: 100) == nil)
        #expect(PhotoDate.taken(Data("not an image".utf8)) == nil)
    }

    @Test func makesMarkdownTables() {
        let table = MinutesText.table([["用語", "意味"], ["屈折", "光が曲がる|こと"], ["焦点"]])
        #expect(table == "| 用語 | 意味 |\n| --- | --- |\n| 屈折 | 光が曲がる／こと |\n| 焦点 |  |")
        let lines = table.components(separatedBy: "\n")
        #expect(lines.allSatisfy(MinutesText.isTableRow) && MinutesText.tableCells(lines[1]) == nil && MinutesText.tableCells(lines[2]) == ["屈折", "光が曲がる／こと"])
        #expect(MinutesText.table([]).isEmpty)
    }

    @MainActor @Test func storesAttachments() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AttachmentStore(data: folder)
        var item = try store.add(Data("photo".utf8), kind: .photo, extension: "jpg", to: "lesson", time: 30)
        item.text = "板書の文字"
        try store.update(item, in: "lesson")
        let drawing = try store.saveDrawing(Data("ink".utf8), width: 700, for: "lesson")
        _ = try store.saveDrawing(Data("ink2".utf8), width: 720, for: "lesson")
        #expect(store.items["lesson"]?.count == 2 && store.drawing(for: "lesson")?.width == 720)
        #expect(try Data(contentsOf: store.url(drawing, in: "lesson")) == Data("ink2".utf8))
        let again = AttachmentStore(data: folder)
        #expect(again.items["lesson"]?.first?.text == "板書の文字" && again.boardLines("lesson") == ["- [00:30] 板書: 板書の文字"])
        try again.remove(item, from: "lesson")
        #expect(again.items["lesson"]?.count == 1 && !FileManager.default.fileExists(atPath: again.url(item, in: "lesson").path))
        again.removeAll("lesson")
        #expect(again.items["lesson"] == nil)
    }

    @Test func showsBoardToTheWriter() {
        var source = MinutesSource(lesson: "理科", title: "文字起こし", lines: [], words: [], schedule: [], headings: [])
        #expect(source.wishes.isEmpty)
        source.board = ["- [12:34] 板書: 入射角"]
        #expect(source.wishes.first?.contains("- [12:34] 板書: 入射角") == true)
        #expect(source.map { $0.replacingOccurrences(of: "入射角", with: "X") }.board == ["- [12:34] 板書: X"])
    }
}
