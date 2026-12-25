import Foundation
import MinutesCore
import UIKit

/// ノートの見た目で、PDF を作ったり印刷したりする
final class NotebookPrinter: UIPrintPageRenderer {
    static let lineHeight: CGFloat = 22
    private let options: PrintOptions
    private let header: String
    private let fixedPaper: CGRect?
    private let insets: UIEdgeInsets

    /// forPDF なら options の紙の大きさで作る。印刷では、プリンターの紙に合わせる。
    init(blocks: [PrintBlock], options: PrintOptions, header: String, forPDF: Bool) {
        self.options = options
        self.header = header
        fixedPaper = forPDF ? CGRect(x: 0, y: 0, width: options.paper.width, height: options.paper.height) : nil
        // ルーズリーフの穴は、紙の端から 1 cm ほどの所に並ぶ
        insets = UIEdgeInsets(top: 8, left: options.leavesHoles ? 86 : 58, bottom: 8, right: 34)
        super.init()
        headerHeight = 36
        footerHeight = 30
        let formatter = UISimpleTextPrintFormatter(attributedText: NotebookPrinter.text(blocks))
        formatter.perPageContentInsets = insets
        addPrintFormatter(formatter, startingAtPageAt: 0)
    }

    override var paperRect: CGRect { fixedPaper ?? super.paperRect }
    override var printableRect: CGRect { fixedPaper ?? super.printableRect }

    /// 罫線と、左の余白の線
    override func drawContentForPage(at pageIndex: Int, in contentRect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let step = NotebookPrinter.lineHeight
        let top = contentRect.minY + insets.top, bottom = contentRect.maxY - insets.bottom
        let left = contentRect.minX + insets.left - 12, right = contentRect.maxX - insets.right + 8
        context.saveGState()
        context.setLineWidth(0.5)
        context.setStrokeColor(UIColor(red: 0.6, green: 0.74, blue: 0.9, alpha: 0.9).cgColor)
        if options.ruling != .plain {
            var y = top + step
            while y <= bottom {
                context.move(to: CGPoint(x: left, y: y))
                context.addLine(to: CGPoint(x: right, y: y))
                y += step
            }
        }
        if options.ruling == .grid {
            var x = left + step
            while x <= right {
                context.move(to: CGPoint(x: x, y: top))
                context.addLine(to: CGPoint(x: x, y: bottom))
                x += step
            }
        }
        context.strokePath()
        context.setLineWidth(0.8)
        context.setStrokeColor(UIColor(red: 0.92, green: 0.5, blue: 0.56, alpha: 0.9).cgColor)
        context.move(to: CGPoint(x: left, y: contentRect.minY))
        context.addLine(to: CGPoint(x: left, y: contentRect.maxY))
        context.strokePath()
        context.restoreGState()
    }

    /// 2 ページ目から、上に科目と日付
    override func drawHeaderForPage(at pageIndex: Int, in headerRect: CGRect) {
        guard pageIndex > 0, !header.isEmpty else { return }
        let text = NSString(string: header)
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8.5), .foregroundColor: UIColor.gray]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: headerRect.maxX - insets.right - size.width, y: headerRect.maxY - size.height - 8), withAttributes: attributes)
    }

    override func drawFooterForPage(at pageIndex: Int, in footerRect: CGRect) {
        guard numberOfPages > 1 else { return }
        let text = NSString(string: "\(pageIndex + 1) / \(numberOfPages)")
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8.5), .foregroundColor: UIColor.gray]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: footerRect.midX - size.width / 2, y: footerRect.minY + 8), withAttributes: attributes)
    }

    func pdf() -> Data {
        let bounds = paperRect
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            prepare(forDrawingPages: NSRange(location: 0, length: numberOfPages))
            for page in 0..<numberOfPages {
                context.beginPage()
                drawPage(at: page, in: bounds)
            }
        }
    }

    /// 行の高さを罫線の幅にそろえる
    static func text(_ blocks: [PrintBlock]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let ink = UIColor(white: 0.13, alpha: 1), pen = UIColor(red: 0.1, green: 0.3, blue: 0.75, alpha: 1)
        for block in blocks {
            let style = NSMutableParagraphStyle()
            var font = UIFont.systemFont(ofSize: 11)
            var color = block.isOwn ? pen : ink
            var rows: CGFloat = 1
            switch block.style {
            case .title:
                font = .boldSystemFont(ofSize: 18)
                rows = 2
            case .subtitle:
                font = .systemFont(ofSize: 9.5)
                color = .darkGray
            case .heading:
                font = .boldSystemFont(ofSize: 13)
                style.paragraphSpacingBefore = lineHeight
            case .subheading:
                font = .boldSystemFont(ofSize: 11.5)
            case .line:
                break
            case .tableHeader:
                font = .boldSystemFont(ofSize: 10)
            case .tableRow:
                font = .systemFont(ofSize: 10)
            }
            style.minimumLineHeight = lineHeight * rows
            style.maximumLineHeight = lineHeight * rows
            let indent = CGFloat(block.indent) * 14
            style.firstLineHeadIndent = indent
            style.headIndent = indent + (block.marker.isEmpty ? 0 : 12)
            let main: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            var strong = main
            strong[.font] = UIFont.boldSystemFont(ofSize: font.pointSize)
            // 「**」で囲んだ所は太字
            for (index, part) in (block.marker + block.text).components(separatedBy: "**").enumerated() where !part.isEmpty {
                result.append(NSAttributedString(string: part, attributes: index % 2 == 1 ? strong : main))
            }
            if !block.times.isEmpty {
                let times = block.times.map { Clock.text($0) }.joined(separator: " ")
                let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.gray, .paragraphStyle: style]
                result.append(NSAttributedString(string: "　" + times, attributes: small))
            }
            result.append(NSAttributedString(string: "\n", attributes: main))
        }
        return result
    }
}

/// 印刷する紙を、A4 か B5 に寄せる
@MainActor final class PaperChooser: NSObject, UIPrintInteractionControllerDelegate {
    private let paper: PaperSize

    init(paper: PaperSize) {
        self.paper = paper
    }

    func printInteractionController(_ printInteractionController: UIPrintInteractionController, choosePaper paperList: [UIPrintPaper]) -> UIPrintPaper {
        UIPrintPaper.bestPaper(forPageSize: CGSize(width: paper.width, height: paper.height), withPapersFrom: paperList)
    }
}

extension AppModel {
    /// 渡すファイルを作って、その場所を返す
    public func exportFile(_ kind: ExportKind, for id: String, hidesNames: Bool, includesAudio: Bool) async throws -> URL {
        let minutes = library.minutes[id]
        let names = hidesNames && kind.canHideNames ? library.names : nil
        let folder = FileManager.default.temporaryDirectory.appending(path: "Export/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var name = "授業"
        if let minutes {
            name = MinutesExport.fileName(minutes)
        } else if let lesson = lessons.lessons[id] {
            name = "\(lesson.date)_\(lesson.subject)"
        }
        let data: Data
        switch kind {
        case .lesson:
            data = try await lessonPackage(id, includesAudio: includesAudio)
        case .cards:
            var cards: [Card] = study.data.cards.values.filter { $0.minutesId == id }
            if let names {
                for index in cards.indices {
                    cards[index].front = names.mask(cards[index].front)
                    cards[index].back = names.mask(cards[index].back)
                }
            }
            data = Data(MinutesExport.ankiTable(cards).utf8)
            name += "_カード"
        case .pdf, .absent, .markdown, .word:
            guard let minutes else { throw ExportFailure.noMinutes }
            switch kind {
            case .pdf:
                let shown = names.map { minutes.masked(by: $0) } ?? minutes
                data = NotebookPrinter(blocks: PrintBlocks.blocks(shown), options: printOptions, header: header(of: minutes), forPDF: true).pdf()
            case .absent:
                let sheet = MinutesExport.absentSheet(minutes, names: names)
                data = NotebookPrinter(blocks: PrintBlocks.body(sheet), options: printOptions, header: header(of: minutes), forPDF: true).pdf()
                name += "_休んだ人へ"
            case .markdown:
                data = Data(MinutesExport.markdown(minutes, names: names).utf8)
            default:
                data = DocxWriter.document(MinutesExport.markdown(minutes, names: names))
            }
        }
        let file = folder.appending(path: "\(name).\(kind.fileExtension)")
        try data.write(to: file, options: .atomic)
        return file
    }

    public var printOptions: PrintOptions {
        PrintOptions(paper: settings.paper, leavesHoles: settings.leavesHoles, ruling: settings.ruling)
    }

    private func header(of minutes: Minutes) -> String {
        "\(minutes.date.label)　\(minutes.subject)　\(minutes.title)"
    }

    /// 議事録を印刷する。休んだ人用の 1 枚も。
    public func printMinutes(_ id: String, absent: Bool, hidesNames: Bool) {
        guard let minutes = library.minutes[id] else { return }
        let names = hidesNames ? library.names : nil
        let blocks = absent ? PrintBlocks.body(MinutesExport.absentSheet(minutes, names: names)) : PrintBlocks.blocks(names.map { minutes.masked(by: $0) } ?? minutes)
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = MinutesExport.fileName(minutes)
        controller.printInfo = info
        controller.printPageRenderer = NotebookPrinter(blocks: blocks, options: printOptions, header: header(of: minutes), forPDF: false)
        let chooser = PaperChooser(paper: settings.paper)
        controller.delegate = chooser
        _ = controller.present(animated: true) { _, _, _ in
            // 印刷が終わるまで、紙を選ぶ係を残す
            withExtendedLifetime(chooser) {}
        }
    }

    /// 授業 1 つ分（議事録、文字起こし、録音、写真）を 1 つのファイルにする
    private func lessonPackage(_ id: String, includesAudio: Bool) async throws -> Data {
        let items = attachments.items[id] ?? []
        var files: [String: Data] = [:]
        for item in items { files[item.file] = try? Data(contentsOf: attachments.url(item, in: id)) }
        let audioFile = includesAudio ? lessons.audioURL(id) : nil
        let audioName = audioFile.map { "audio." + $0.pathExtension }
        let transcript = lessons.transcriptURL(id).flatMap { try? Data(contentsOf: $0) }
        let manifest = try LessonPackage.manifest(
            minutes: library.minutes[id], lesson: lessons.lessons[id], attachments: items.filter { files[$0.file] != nil },
            audioName: audioName, hasTranscript: transcript != nil)
        // 録音は大きいので、読むのと ZIP にするのは画面の外で
        return try await Task.detached(priority: .userInitiated) { () throws -> Data in
            let audio = try audioFile.map { try Data(contentsOf: $0) }
            return LessonPackage.zip(manifest: manifest, transcript: transcript, audio: audio, audioName: audioName, files: files)
        }.value
    }

    /// ほかの iPad から受け取った授業を入れる。新しい授業の id を返す。
    public func importPackage(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let contents = try LessonPackage.read(Data(contentsOf: url))
        let manifest = contents.manifest
        guard manifest.minutes != nil || manifest.lesson != nil else { throw ExportFailure.empty }
        let id = UUID().uuidString.lowercased()
        if var lesson = manifest.lesson ?? manifest.minutes.map({ Lesson(date: $0.date, period: $0.period, subject: $0.subject, startedAt: Date()) }),
           manifest.lesson != nil || contents.audio != nil || contents.transcript != nil {
            lesson.id = id
            lesson.source = nil
            lesson.fail(nil)
            if lesson.stage == .recording { lesson.stage = .recorded }
            if manifest.minutes != nil { lesson.stage = .summarized }
            try lessons.save(lesson)
            if let audio = contents.audio, let audioName = manifest.audioName {
                let target = audioName.hasSuffix(".caf") ? lessons.recordingURL(id) : lessons.encodedURL(id)
                if let target { try audio.write(to: target, options: .atomic) }
            }
            if let transcript = contents.transcript, let target = lessons.transcriptURL(id) { try transcript.write(to: target, options: .atomic) }
        }
        for item in manifest.attachments {
            if let data = contents.files[item.file] { try attachments.adopt(item, data: data, to: id) }
        }
        if var minutes = manifest.minutes {
            minutes.id = id
            minutes.conflictOf = nil
            try library.save(minutes)
        }
        return id
    }
}

enum ExportFailure: LocalizedError {
    case noMinutes, empty

    var errorDescription: String? {
        switch self {
        case .noMinutes: "まだ議事録がありません。"
        case .empty: "授業のファイルの中身が空でした。"
        }
    }
}
