import CoreGraphics
import UIKit
import XCTest

/// 画面の試験に共通の道具。アプリは Minutes.swiftpm からビルドし、データは Tests/demo.py で入れておく。
/// データは試験ごとに戻さないので、ほかの試験が見る所は変えない。
class ScreenTest: XCTestCase {
    private(set) var app: XCUIApplication!
    /// 試験ごとに足す、起動の時の指定
    var arguments: [String] { [] }

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication(bundleIdentifier: "jp.jugyogijiroku.minutes")
        // 最初の案内は出さない
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-welcomed", "YES"] + arguments
        launch()
    }

    override func tearDown() {
        let title = name.filter(\.isLetter)
        photo("\(title)-end")
        // 失敗した時に、画面に何があったかを調べる
        if let folder, testRun?.hasSucceeded == false {
            try? app.debugDescription.write(toFile: "\(folder)/\(title).txt", atomically: true, encoding: .utf8)
        }
    }

    var folder: String? { ProcessInfo.processInfo.environment["SCREENS"] }

    // MARK: 起動

    /// シミュレーターは時々、アプリを開いても画面が真っ黒のままで、押しても届かないことがある。その時は開き直す。
    func launch() {
        for _ in 0..<3 {
            app.launch()
            if isShowing() { return }
            XCTContext.runActivity(named: "画面が真っ黒のままなので、開き直す") { _ in
                // その間に、固まったアプリの中を CI が記録する
                sleep(20)
                app.terminate()
            }
        }
        XCTFail("画面が真っ黒のまま")
    }

    private func isShowing() -> Bool {
        for _ in 0..<10 {
            // 写真を撮れない時は分からないので、そのまま先へ進む
            guard let image = screenshot("起動した画面")?.image.cgImage else { return true }
            if ScreenTest.brightness(of: image) > 10 { return true }
            sleep(2)
        }
        return false
    }

    /// 今の画面の明るさ
    func brightness(_ name: String) -> Int { screenshot(name)?.image.cgImage.map(ScreenTest.brightness) ?? 0 }

    /// 字と背景の、明るさの差（0 から 255）
    func contrast(of element: XCUIElement) -> Int {
        guard let image = screenshot(element.label)?.image.cgImage else { return 0 }
        let frame = element.frame, screen = app.frame.size
        // 横向きの画面の写真は、縦向きのまま届く
        let isTurned = (image.width > image.height) != (screen.width > screen.height)
        let place = isTurned ? CGRect(x: screen.height - frame.maxY, y: frame.minX, width: frame.height, height: frame.width) : frame
        let scale = CGFloat(image.width) / (isTurned ? screen.height : screen.width)
        guard let part = image.cropping(to: place.applying(CGAffineTransform(scaleX: scale, y: scale))) else { return 0 }
        let values = ScreenTest.pixels(of: part, side: 96)
        return Int(values.max() ?? 0) - Int(values.min() ?? 0)
    }

    /// 0 から 255
    private static func brightness(of image: CGImage) -> Int {
        let values = pixels(of: image, side: 16)
        return values.reduce(0) { $0 + Int($1) } / values.count
    }

    /// 縦と横が side 個ずつになるように縮めた、明るさ
    private static func pixels(of image: CGImage, side: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: side * side)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return pixels
    }

    // MARK: 写真

    /// 後で見た目を見るための写真
    func photo(_ name: String) {
        guard let folder else { return }
        try? screenshot(name)?.pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    /// 遅いシミュレーターでは撮影が時間切れになることがあり、その時は nil を返して先へ進む
    private func screenshot(_ name: String) -> XCUIScreenshot? {
        var found: XCUIScreenshot?
        continueAfterFailure = true
        defer { continueAfterFailure = false }
        XCTExpectFailure("写真を撮れなかった: \(name)", strict: false) {
            let taken = XCUIScreen.main.screenshot()
            if !taken.pngRepresentation.isEmpty { found = taken }
        }
        return found
    }

    // MARK: 探す

    func waitFor(_ element: XCUIElement, _ seconds: TimeInterval = 60, line: UInt = #line) {
        XCTAssert(element.waitForExistence(timeout: seconds), "見つからない: \(element)", line: line)
    }

    /// 種類を問わず、条件に合う最初のもの
    func find(_ format: String, _ words: String...) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: words)).firstMatch
    }

    /// 宿題の一覧の 1 件。科目と期限もまとめて 1 つの名前になっている。
    func homework(_ text: String) -> XCUIElement { find("label BEGINSWITH %@", text + "、") }

    /// 縦に伸びる入力欄は、OS によって種類が変わる
    private let fieldTypes = [XCUIElement.ElementType.textField, .textView].map { NSNumber(value: $0.rawValue) }

    func field(_ name: String) -> XCUIElement {
        let predicate = NSPredicate(format: "elementType IN %@ AND (label == %@ OR placeholderValue == %@)", fieldTypes, name, name)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    /// 縦に伸びる入力欄は、文字が入ると名前では見つからなくなるので、入っている文字で探す
    func field(holding text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "elementType IN %@ AND value == %@", fieldTypes, text)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    // MARK: 操作

    /// 遅いシミュレーターでは、押したことが伝わらないことがある。切り替わらなければ、もう一度押す。
    func open(_ tab: String, line: UInt = #line) {
        let button = app.tabBars.buttons[tab].exists ? app.tabBars.buttons[tab] : app.buttons[tab].firstMatch
        waitFor(button, line: line)
        for _ in 0..<3 {
            button.tap()
            for _ in 0..<10 where !button.isSelected { sleep(1) }
            if button.isSelected { return }
        }
        XCTFail("「\(tab)」に切り替わらない", line: line)
    }

    /// 設定の項目を開く
    func openSettings(_ row: String, title: String) {
        scroll(to: app.staticTexts[row].firstMatch)
        app.staticTexts[row].firstMatch.tap()
        waitFor(app.navigationBars[title])
    }

    /// 遅いシミュレーターでは、押したことが伝わらないことがある。画面が変わらなければ、もう一度だけ押す
    func select(_ segment: XCUIElement, toShow element: XCUIElement, line: UInt = #line) {
        segment.tap()
        if !element.waitForExistence(timeout: 20) { segment.tap() }
        waitFor(element, line: line)
    }

    /// 設定のスイッチを切り替える。行のどこを押しても切り替わる。
    func turn(_ name: String, on isOn: Bool, line: UInt = #line) {
        let row = app.switches[name]
        scroll(to: row)
        row.tap()
        let predicate = NSPredicate(format: "value == %@", isOn ? "1" : "0")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: row)], timeout: 20), .completed, line: line)
    }

    /// 見える所まで下へ送る
    func scroll(to element: XCUIElement) {
        for _ in 0..<10 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        waitFor(element)
        // 画面の下の帯（再生の道具など）の裏にあっても、押せることになっているので、もう少し送る
        if element.frame.midY > app.frame.maxY - 90 { app.swipeUp(velocity: .slow) }
    }

    // MARK: 録音

    /// 「今日」で、今の授業の録音を始める
    func startRecording() throws {
        let current = app.buttons.matching(identifier: "録音").element(boundBy: 2)
        waitFor(current)
        scroll(to: current)
        current.tap()
        allowSpeech()
        if app.alerts["できませんでした"].waitForExistence(timeout: 15) {
            photo("recording-failed")
            throw XCTSkip("音声の入力がない: \(app.alerts.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        waitFor(app.buttons["終える"])
    }

    private static var isSpeechAllowed = false

    /// 初めて録音するか取り込んだ時に、音声認識の許可を聞かれるので答える
    func allowSpeech() {
        guard !ScreenTest.isSpeechAllowed else { return }
        ScreenTest.isSpeechAllowed = true
        // iPadOS が出す画面なので、シミュレーターの言葉になる
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
            .matching(NSPredicate(format: "label == 'Allow' OR label == '許可'")).firstMatch
        if allow.waitForExistence(timeout: 30) { allow.tap() }
    }

    func finishRecording() {
        waitFor(app.buttons["終える"])
        app.buttons["終える"].tap()
        waitFor(app.buttons["録音を終える"])
        app.buttons["録音を終える"].tap()
        XCTAssert(app.buttons["終える"].waitForNonExistence(timeout: 30))
    }

    // MARK: アプリのキーボード

    /// 出ているキーと変換の候補の場所
    func keyPlaces(line: UInt = #line) throws -> [String: CGRect] {
        waitFor(find("identifier == %@", "key-delete"), line: line)
        var places: [String: CGRect] = [:]
        func collect(_ element: XCUIElementSnapshot) {
            if element.identifier.hasPrefix("key-") { places[String(element.identifier.dropFirst(4))] = element.frame }
            for child in element.children { collect(child) }
        }
        collect(try app.snapshot())
        return places
    }

    /// キーの真ん中。アプリ全体を基準にすると、押すたびに画面をすべて調べ直して遅いので、消すキーを基準にする。
    private func center(of key: String, in places: [String: CGRect], line: UInt) throws -> XCUICoordinate {
        let place = try XCTUnwrap(places[key], "キーがない: \(key)", line: line), base = try XCTUnwrap(places["delete"], line: line)
        return find("identifier == %@", "key-delete").coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: place.midX - base.minX, dy: place.midY - base.minY))
    }

    /// 1 つの面にあるキーを順に押す
    func press(_ keys: String..., line: UInt = #line) throws { try tap(keys, line: line) }

    /// ローマ字や数字を 1 文字ずつ打ち、入力欄に text が足されたことを確かめる。
    /// Mac が手一杯だと、押したことがアプリに伝わらないことがある。足りなければ、消して打ち直す。
    func enter(_ letters: String, as text: String, line: UInt = #line) throws {
        let before = typed()
        for _ in 0..<3 {
            try tap(letters.map { String($0) }, line: line)
            guard let before, var now = typed() else { return }
            for _ in 0..<3 where !now.isAdded(text, to: before) {
                sleep(1)
                now = typed() ?? now
            }
            if now.isAdded(text, to: before) { return }
            print("打ち直す: \(letters) を打つと「\(now.text.dropFirst(before.text.count))」になった")
            try tap(Array(repeating: "delete", count: max(0, now.text.count - before.text.count)), line: line)
        }
        XCTFail("打てない: \(letters)", line: line)
    }

    /// 入力欄に入っている文字。パスワードは、文字の数だけが分かる。
    private struct Typed {
        var text: String
        var isSecret: Bool

        func isAdded(_ added: String, to old: Typed) -> Bool {
            isSecret ? text.count == old.text.count + added.count : text == old.text + added
        }
    }

    /// 今打っている入力欄
    private func typed() -> Typed? {
        guard let field = try? find("hasKeyboardFocus == YES").snapshot() else { return nil }
        let text = field.value as? String ?? ""
        return Typed(text: text == field.placeholderValue ? "" : text, isSecret: field.elementType == .secureTextField)
    }

    private func tap(_ keys: [String], line: UInt) throws {
        let places = try keyPlaces(line: line)
        for key in keys { try center(of: key, in: places, line: line).tap() }
    }

    /// 押したまま、上下左右に動かす
    func flick(_ key: String, _ move: CGVector, line: UInt = #line) throws {
        let start = try center(of: key, in: try keyPlaces(line: line), line: line)
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(move))
    }

    /// 変換の候補の並びを、横に送る
    func slideCandidates(_ distance: CGFloat, line: UInt = #line) {
        let key = find("identifier == %@", "key-delete")
        waitFor(key, line: line)
        // 消すキーのすぐ上に、候補が並んでいる
        let start = key.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 0, dy: -24))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 0)))
    }

    /// 変換の候補を選ぶ
    func choose(_ text: String, line: UInt = #line) {
        let candidate = find("identifier BEGINSWITH 'candidate-' AND label == %@", text)
        waitFor(candidate, line: line)
        for _ in 0..<3 {
            candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            // 選ぶと、候補はなくなる
            if candidate.waitForNonExistence(timeout: 10) { return }
            print("押し直す: 候補の「\(text)」")
        }
        XCTFail("候補を選べない: \(text)", line: line)
    }
}
