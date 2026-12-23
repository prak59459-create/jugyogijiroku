import Foundation
import Testing
@testable import MinutesCore

#if canImport(AppKit)
import AppKit
#endif

/// 書き出し（PDF の段落、Markdown、Word、Anki、授業ごとのファイル）
@Suite struct ExportTests {
    private let minutes = Minutes(
        date: day("2027-04-12"), period: 2, subject: "理科", title: "光の屈折/反射: まとめ?",
        body: """
            ## 要点
            - 光は水から空気に出る時に曲がる [12:34]
              1. 入射角と屈折角
            ### 実験
            | 用語 | 意味 |
            | --- | --- |
            | 焦点 | 光が集まる点 |
            ## 宿題
            - [ ] ワーク p.20 を解く（4月14日まで）
            ## 次回
            - 実験。白衣を持ってくる
            ## 自分のメモ
            - [ ] 田中さんに聞く
            """)

    @Test func checksumsMatchZip() {
        #expect(CRC32.checksum(Data("hello".utf8)) == 0x3610_A686)
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.checksum(Data()) == 0)
    }

    @Test func zipRoundTrip() throws {
        var zip = ZipWriter()
        zip.add("あ.txt", Data("あいう".utf8))
        zip.add("dir/b.bin", Data([0, 1, 2, 255]))
        zip.add("empty", Data())
        let data = zip.finish()
        #expect(Array(data.prefix(4)) == [0x50, 0x4B, 0x03, 0x04])
        let entries = try ZipReader.entries(data)
        #expect(entries == ["あ.txt": Data("あいう".utf8), "dir/b.bin": Data([0, 1, 2, 255]), "empty": Data()])
        #expect(throws: ZipReader.Failure.self) { try ZipReader.entries(Data([1, 2, 3])) }
        #expect(throws: ZipReader.Failure.self) { try ZipReader.entries(data.prefix(data.count - 5)) }
    }

    @Test func namesFiles() {
        #expect(MinutesExport.fileName(minutes) == "2027-04-12_2限_理科_光の屈折・反射・ まとめ・")
        var long = minutes
        long.title = String(repeating: "長", count: 200)
        #expect(MinutesExport.fileName(long).count == 80)
    }

    @Test func writesMarkdownWithoutNames() {
        var names = NameBook()
        names.detect(in: minutes.body)
        let text = MinutesExport.markdown(minutes, names: names)
        #expect(text.hasPrefix("# 光の屈折/反射: まとめ?\n\n4月12日（月） 2時間目 理科\n\n## 要点"))
        #expect(!text.contains("田中") && text.contains("［名前1］さんに聞く"))
        #expect(MinutesExport.markdown(minutes).contains("田中さん"))
    }

    @Test func writesSheetForAbsentFriend() {
        let sheet = MinutesExport.absentSheet(minutes)
        #expect(sheet.hasPrefix("# 4月12日（月） 理科「光の屈折/反射: まとめ?」のまとめ"))
        #expect(sheet.contains("## 要点\n\n- 光は水から空気に出る時に曲がる\n- 入射角と屈折角"))
        #expect(sheet.contains("## 宿題\n\n- ワーク p.20 を解く（4月14日まで）"))
        #expect(sheet.contains("## 次回と持ち物\n\n- 実験。白衣を持ってくる"))
        // 自分のメモと表は入れない
        #expect(!sheet.contains("田中") && !sheet.contains("焦点") && !sheet.contains("[12:34]"))
        let empty = Minutes(date: day("2027-04-12"), period: nil, subject: "国語", title: "", body: "")
        #expect(MinutesExport.absentSheet(empty).contains("まだ書かれていません"))
    }

    @Test func writesAnkiTable() {
        let cards = [
            Card(id: "b", minutesId: "m1", subject: "理科 第1分野", front: "焦点", back: "光が\n集まる点"),
            Card(id: "a", minutesId: "m1", subject: "理科", front: "屈折\tとは", back: "光が曲がること"),
        ]
        #expect(MinutesExport.ankiTable(cards) == "#separator:tab\n#html:true\n#tags column:3\n屈折 とは\t光が曲がること\t理科\n焦点\t光が<br>集まる点\t理科_第1分野\n")
    }

    @Test func writesWordFile() throws {
        let data = DocxWriter.document(MinutesExport.markdown(minutes) + "- **大事**: <曲がる> & 進む\u{0B}\n- [x] 終わった\n")
        let entries = try ZipReader.entries(data)
        #expect(Set(entries.keys) == ["[Content_Types].xml", "_rels/.rels", "word/_rels/document.xml.rels", "word/document.xml"])
        let document = try #require(entries["word/document.xml"])
        // どの部品も、正しい XML になっている
        for part in entries.values { #expect(XMLParser(data: part).parse()) }
        let xml = String(decoding: document, as: UTF8.self)
        #expect(xml.contains("<w:b/>") && xml.contains("&lt;曲がる&gt; &amp; 進む") && xml.contains("<w:tbl>"))
        #expect(xml.contains("☑ 終わった") && xml.contains("☐ ワーク") && xml.contains("・光は水から空気に出る時に曲がる　[12:34]"))
        #if canImport(AppKit)
        // Mac の文書の読み込みでも開ける
        let text = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil).string
        #expect(text.contains("光が集まる点") && text.contains("終わった"))
        #endif
    }

    @Test func makesPrintBlocks() {
        let blocks = PrintBlocks.blocks(minutes)
        #expect(Array(blocks.prefix(3)) == [
            PrintBlock(style: .title, text: "光の屈折/反射: まとめ?"),
            PrintBlock(style: .subtitle, text: "4月12日（月）　2時間目　理科"),
            PrintBlock(style: .heading, text: "要点"),
        ])
        #expect(blocks[3] == PrintBlock(style: .line, text: "光は水から空気に出る時に曲がる", marker: "・", times: [754]))
        #expect(blocks[4] == PrintBlock(style: .line, text: "入射角と屈折角", marker: "1. ", indent: 1))
        #expect(blocks[5] == PrintBlock(style: .subheading, text: "実験"))
        #expect(blocks[6] == PrintBlock(style: .tableHeader, text: "用語　｜　意味"))
        #expect(blocks[7] == PrintBlock(style: .tableRow, text: "焦点　｜　光が集まる点"))
        #expect(blocks.last == PrintBlock(style: .line, text: "田中さんに聞く", marker: "☐ ", isOwn: true))
        #expect(blocks.filter(\.isOwn).count == 1)
    }

    @Test func packsWholeLesson() throws {
        let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(timeIntervalSince1970: 1_807_000_000))
        let photo = Attachment(kind: .photo, file: "p1.jpg", time: 754, text: "入射角 > 屈折角")
        let manifest = try LessonPackage.manifest(minutes: minutes, lesson: lesson, attachments: [photo], audioName: "audio.m4a", hasTranscript: true)
        let zip = LessonPackage.zip(
            manifest: manifest, transcript: Data(#"{"utterances":[]}"#.utf8), audio: Data([1, 2, 3]), audioName: "audio.m4a",
            files: ["p1.jpg": Data([9, 8])])
        let contents = try LessonPackage.read(zip)
        #expect(contents.manifest.minutes == minutes && contents.manifest.lesson == lesson && contents.manifest.attachments == [photo])
        #expect(contents.audio == Data([1, 2, 3]) && contents.files == ["p1.jpg": Data([9, 8])] && contents.manifest.hasTranscript)
        #expect(contents.transcript == Data(#"{"utterances":[]}"#.utf8))
        // 録音を入れない時
        let small = try LessonPackage.read(LessonPackage.zip(
            manifest: LessonPackage.manifest(minutes: minutes, lesson: nil, attachments: [], audioName: nil, hasTranscript: false),
            transcript: nil, audio: nil, audioName: nil, files: [:]))
        #expect(small.audio == nil && small.transcript == nil && small.manifest.lesson == nil && small.manifest.minutes == minutes)
        var other = ZipWriter()
        other.add("note.txt", Data("x".utf8))
        let foreign = other.finish()
        #expect(throws: ZipReader.Failure.self) { _ = try LessonPackage.read(foreign) }
    }
}
