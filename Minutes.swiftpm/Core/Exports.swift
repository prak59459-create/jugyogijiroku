import Foundation
import MinutesEngine

/// 議事録を、ほかのアプリで使える形にする
public enum MinutesExport {
    /// ファイルの名前。日付、時限、科目、題名。
    public static func fileName(_ minutes: Minutes) -> String {
        let parts = [minutes.date.description, minutes.period.map { "\($0)限" }, minutes.subject, minutes.title].compactMap { $0 }.filter { !$0.isEmpty }
        let name = parts.joined(separator: "_").replacing(#/[\/\\:*?"<>|\p{Cc}]/#, with: "・")
        return String(name.prefix(80))
    }

    /// 見出しを付けた Markdown。names を渡すと、人の名前を伏せる。
    public static func markdown(_ minutes: Minutes, names: NameBook? = nil) -> String {
        let text = "# \(minutes.title)\n\n\(minutes.date.label) \(periodLabel(minutes.period)) \(minutes.subject)\n\n\(minutes.body)\n"
        return names.map { $0.mask(text) } ?? text
    }

    /// 休んだ人に渡す 1 枚。要点、宿題、持ち物と次回、テスト範囲だけ。
    public static func absentSheet(_ minutes: Minutes, names: NameBook? = nil) -> String {
        let sections = MinutesText.sections(of: minutes.body)
        var parts = ["# \(minutes.date.label) \(minutes.subject)「\(minutes.title)」のまとめ"]
        for heading in [SubjectTemplate.keyPoints, SubjectTemplate.homework, SubjectTemplate.next, SubjectTemplate.exam] {
            let found = sections.first { $0.heading == heading }?.lines ?? []
            // 表と小見出しは、1 枚には入れない
            let lines = found.compactMap { (line: String) -> String? in
                guard !MinutesText.isTableRow(line) else { return nil }
                let note = NoteLine(line)
                return note.text.isEmpty || note.kind == .heading ? nil : "- " + note.text
            }
            guard !lines.isEmpty else { continue }
            let title = heading == SubjectTemplate.next ? "次回と持ち物" : heading
            parts.append("## \(title)\n\n" + lines.prefix(heading == SubjectTemplate.keyPoints ? 6 : 10).joined(separator: "\n"))
        }
        if parts.count == 1 { parts.append("要点などが、まだ書かれていません。") }
        let text = parts.joined(separator: "\n\n") + "\n"
        return names.map { $0.mask(text) } ?? text
    }

    /// Anki などに読み込める、タブ区切りの表（問い、答え、タグ）
    public static func ankiTable(_ cards: [Card]) -> String {
        func clean(_ text: String) -> String {
            text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "<br>")
        }
        let lines = cards.sorted { ($0.minutesId, $0.front) < ($1.minutesId, $1.front) }.map { (card: Card) -> String in
            let tag = card.subject.replacingOccurrences(of: " ", with: "_")
            return [clean(card.front), clean(card.back), tag].joined(separator: "\t")
        }
        return (["#separator:tab", "#html:true", "#tags column:3"] + lines).joined(separator: "\n") + "\n"
    }
}

/// Word のファイル（.docx）を作る
public enum DocxWriter {
    public static func document(_ markdown: String) -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Data(contentTypes.utf8))
        zip.add("_rels/.rels", Data(relations.utf8))
        zip.add("word/_rels/document.xml.rels", Data(documentRelations.utf8))
        zip.add("word/document.xml", Data(body(markdown).utf8))
        return zip.finish()
    }

    private static let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
        </Types>
        """

    private static let relations = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
        </Relationships>
        """

    private static let documentRelations = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>
        """

    /// Markdown の見出し、箇条書き、チェック、表、太字を、Word の段落にする
    public static func body(_ markdown: String) -> String {
        var paragraphs: [String] = [], table: [[String]] = []
        func flush() {
            guard !table.isEmpty else { return }
            paragraphs.append(tableXML(table))
            table = []
        }
        for line in markdown.components(separatedBy: "\n") {
            if MinutesText.isTableRow(line) {
                if let cells = MinutesText.tableCells(line) { table.append(cells) }
                continue
            }
            flush()
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if let match = trimmed.prefixMatch(of: #/(#{1,6})\s+/#) {
                let level = match.1.count, text = String(trimmed[match.range.upperBound...])
                paragraphs.append(paragraph(text, size: level == 1 ? 36 : level == 2 ? 30 : 26, bold: true))
                continue
            }
            let note = NoteLine(line)
            let times = note.times.map { "[\(Clock.text($0))] " }.joined()
            let prefix: String
            switch note.kind {
            case .bullet: prefix = "・"
            case .number(let number): prefix = "\(number). "
            case .check(let done): prefix = done ? "☑ " : "☐ "
            case .text, .heading: prefix = ""
            }
            paragraphs.append(paragraph(prefix + note.text + (times.isEmpty ? "" : "　" + times), indent: note.indent, bold: note.kind == .heading))
        }
        flush()
        return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\
            \(paragraphs.joined())<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>\
            <w:pgMar w:top="1418" w:right="1134" w:bottom="1418" w:left="1134" w:header="851" w:footer="992" w:gutter="0"/></w:sectPr>\
            </w:body></w:document>
            """
    }

    private static func paragraph(_ text: String, size: Int = 22, indent: Int = 0, bold: Bool = false) -> String {
        let spacing = indent > 0 ? "<w:ind w:left=\"\(indent * 420)\"/>" : ""
        return "<w:p><w:pPr>\(spacing)</w:pPr>\(runs(text, size: size, bold: bold))</w:p>"
    }

    /// 「**」で囲んだ所は太字
    private static func runs(_ text: String, size: Int, bold: Bool) -> String {
        let parts = text.components(separatedBy: "**")
        return parts.enumerated().compactMap { index, part -> String? in
            guard !part.isEmpty else { return nil }
            let isBold = bold || index % 2 == 1
            return "<w:r><w:rPr>\(isBold ? "<w:b/>" : "")<w:sz w:val=\"\(size)\"/></w:rPr><w:t xml:space=\"preserve\">\(escape(part))</w:t></w:r>"
        }.joined()
    }

    private static func tableXML(_ rows: [[String]]) -> String {
        let border = "<w:tblBorders>" + ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"999999\"/>" }.joined() + "</w:tblBorders>"
        let body = rows.enumerated().map { index, cells in
            "<w:tr>" + cells.map { "<w:tc><w:p>\(runs($0, size: 21, bold: index == 0))</w:p></w:tc>" }.joined() + "</w:tr>"
        }.joined()
        return "<w:tbl><w:tblPr><w:tblW w:w=\"0\" w:type=\"auto\"/>\(border)</w:tblPr>\(body)</w:tbl><w:p/>"
    }

    static func escape(_ text: String) -> String {
        // XML に書けない制御文字は落とす（タブと改行は残す）
        let allowed = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 0x20 || $0.value == 0x09 || $0.value == 0x0A || $0.value == 0x0D }))
        return allowed.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// 授業 1 つ分を、ほかの iPad のこのアプリに渡すファイル（ZIP）
public enum LessonPackage {
    public static let fileExtension = "jugyo.zip"
    static let manifestName = "jugyogijiroku.json"

    public struct Manifest: Codable, Equatable {
        public var version = 1
        public var minutes: Minutes?
        /// Minutes の JSON には番号が入らないので、別に入れておく
        public var minutesId: String?
        public var lesson: Lesson?
        public var attachments: [Attachment] = []
        /// audio.m4a か audio.caf。録音を入れなければ nil。
        public var audioName: String?
        public var hasTranscript = false
    }

    public struct Contents {
        public var manifest: Manifest
        public var transcript: Data?
        public var audio: Data?
        public var files: [String: Data]
    }

    /// 目次を JSON にする。重い ZIP づくりの前に、画面の側で済ませる。
    public static func manifest(minutes: Minutes?, lesson: Lesson?, attachments: [Attachment], audioName: String?, hasTranscript: Bool) throws -> Data {
        var manifest = Manifest(minutes: minutes, minutesId: minutes?.id, lesson: lesson)
        manifest.attachments = attachments
        manifest.audioName = audioName
        manifest.hasTranscript = hasTranscript
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(manifest)
    }

    /// files は attachments/ の中に入れるファイル（名前と中身）
    public static func zip(manifest: Data, transcript: Data?, audio: Data?, audioName: String?, files: [String: Data]) -> Data {
        var zip = ZipWriter()
        zip.add(manifestName, manifest)
        if let transcript { zip.add("transcript.json", transcript) }
        if let audio, let audioName { zip.add(audioName, audio) }
        for name in files.keys.sorted() { zip.add("attachments/\(name)", files[name] ?? Data()) }
        return zip.finish()
    }

    public static func read(_ data: Data) throws -> Contents {
        let entries = try ZipReader.entries(data)
        guard let manifestData = entries[manifestName] else { throw ZipReader.Failure.broken }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var manifest = try decoder.decode(Manifest.self, from: manifestData)
        if let id = manifest.minutesId ?? manifest.lesson?.id { manifest.minutes?.id = id }
        var files: [String: Data] = [:]
        for (name, content) in entries where name.hasPrefix("attachments/") { files[String(name.dropFirst("attachments/".count))] = content }
        let audio = manifest.audioName.flatMap { entries[$0] }
        return Contents(manifest: manifest, transcript: entries["transcript.json"], audio: audio, files: files)
    }
}

/// 紙の大きさ（ポイント）
public enum PaperSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case a4, b5

    public var id: String { rawValue }
    public var label: String { self == .a4 ? "A4" : "B5" }
    public var width: Double { self == .a4 ? 595.3 : 515.9 }
    public var height: Double { self == .a4 ? 841.9 : 728.5 }
}

/// ノートの紙の線
public enum Ruling: String, CaseIterable, Identifiable, Codable, Sendable {
    case lines, grid, plain

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .lines: "横線"
        case .grid: "方眼"
        case .plain: "無地"
        }
    }
}

/// 渡す形
public enum ExportKind: String, CaseIterable, Identifiable, Sendable {
    case pdf, absent, markdown, word, lesson, cards

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .pdf: "PDF（ノートの見た目）"
        case .absent: "休んだ人に渡す 1 枚（PDF）"
        case .markdown: "Markdown"
        case .word: "Word"
        case .lesson: "授業ごと（録音と写真も。このアプリで開く）"
        case .cards: "この授業のカード（Anki）"
        }
    }

    public var symbol: String {
        switch self {
        case .pdf: "doc.richtext"
        case .absent: "person.crop.circle.badge.questionmark"
        case .markdown: "number"
        case .word: "doc.text"
        case .lesson: "shippingbox"
        case .cards: "rectangle.on.rectangle"
        }
    }

    public var fileExtension: String {
        switch self {
        case .pdf, .absent: "pdf"
        case .markdown: "md"
        case .word: "docx"
        case .lesson: LessonPackage.fileExtension
        case .cards: "txt"
        }
    }

    /// 名前を伏せられる形
    public var canHideNames: Bool { self != .lesson }
}

/// 印刷と PDF の決まり
public struct PrintOptions: Equatable, Sendable {
    public var paper = PaperSize.a4
    /// ルーズリーフの穴の分、左を空ける
    public var leavesHoles = false
    public var ruling = Ruling.lines

    public init(paper: PaperSize = PaperSize.a4, leavesHoles: Bool = false, ruling: Ruling = Ruling.lines) {
        self.paper = paper
        self.leavesHoles = leavesHoles
        self.ruling = ruling
    }
}

/// 印刷する時の 1 段落
public struct PrintBlock: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        case title, subtitle, heading, subheading, line, tableHeader, tableRow
    }

    public var style: Style
    public var text: String
    public var marker = ""
    public var indent = 0
    /// 自分で書いた文（青い字）
    public var isOwn = false
    public var times: [Double] = []
}

public enum PrintBlocks {
    public static func blocks(_ minutes: Minutes) -> [PrintBlock] {
        let title = minutes.title.isEmpty ? minutes.subject : minutes.title
        let subtitle = [minutes.date.label, periodLabel(minutes.period), minutes.subject].filter { !$0.isEmpty }.joined(separator: "　")
        return [PrintBlock(style: .title, text: title), PrintBlock(style: .subtitle, text: subtitle)] + body(minutes.body)
    }

    /// Markdown の行を、印刷の段落にする
    public static func body(_ markdown: String) -> [PrintBlock] {
        var blocks: [PrintBlock] = [], heading = "", isFirstRow = true
        for line in markdown.components(separatedBy: "\n") {
            if MinutesText.isTableRow(line) {
                guard let cells = MinutesText.tableCells(line) else { continue }
                blocks.append(PrintBlock(style: isFirstRow ? .tableHeader : .tableRow, text: cells.joined(separator: "　｜　")))
                isFirstRow = false
                continue
            }
            isFirstRow = true
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let match = trimmed.prefixMatch(of: #/(#{1,2})\s+/#) {
                let text = String(trimmed[match.range.upperBound...])
                if match.1.count == 1 {
                    blocks.append(PrintBlock(style: .title, text: text))
                } else {
                    heading = text
                    blocks.append(PrintBlock(style: .heading, text: text))
                }
                continue
            }
            let note = NoteLine(line)
            guard !note.text.isEmpty else { continue }
            var block = PrintBlock(style: .line, text: note.text, indent: note.indent, isOwn: heading == SubjectTemplate.memo, times: note.times)
            switch note.kind {
            case .heading: block.style = .subheading
            case .bullet: block.marker = "・"
            case .number(let number): block.marker = number + ". "
            case .check(let done): block.marker = done ? "☑ " : "☐ "
            case .text: break
            }
            blocks.append(block)
        }
        return blocks
    }
}
