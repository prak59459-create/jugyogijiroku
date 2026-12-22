import XCTest

/// アプリを実際に操作し、画面の写真を残す。データは Tests/demo.py で入れておく。
/// データは試験ごとに戻さないので、ほかの試験が見る所は変えない。
/// 端末内 AI の部品にシミュレーター版がないため、アプリは Minutes.swiftpm からビルドしたものを使う。
final class Screens: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication(bundleIdentifier: "jp.jugyogijiroku.minutes")
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()
    }

    override func tearDown() {
        photo("\(name.filter(\.isLetter))-end")
    }

    private func photo(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENS"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    private func waitFor(_ element: XCUIElement, _ seconds: TimeInterval = 15, line: UInt = #line) {
        XCTAssert(element.waitForExistence(timeout: seconds), "見つからない: \(element)", line: line)
    }

    private func open(_ tab: String) {
        let button = app.tabBars.buttons[tab].exists ? app.tabBars.buttons[tab] : app.buttons[tab].firstMatch
        waitFor(button)
        button.tap()
    }

    /// 見える所まで下へ送る
    private func scroll(to element: XCUIElement) {
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        waitFor(element)
    }

    /// 縦に伸びる入力欄は、OS によって種類が変わる
    private func field(_ name: String) -> XCUIElement {
        let types = [XCUIElement.ElementType.textField, .textView].map { NSNumber(value: $0.rawValue) }
        let predicate = NSPredicate(format: "elementType IN %@ AND (label == %@ OR placeholderValue == %@)", types, name, name)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    func testToday() {
        waitFor(app.staticTexts["数学"].firstMatch)
        waitFor(app.buttons["光の性質"])
        waitFor(app.staticTexts["実験レポート"])
        waitFor(app.staticTexts["国語の録音が途中で止まりました"])
        photo("today")
        XCUIDevice.shared.orientation = .portrait
        photo("today-portrait")

        app.buttons["ここまでで終える"].tap()
        XCTAssert(app.staticTexts["国語の録音が途中で止まりました"].waitForNonExistence(timeout: 10))
    }

    func testMinutes() {
        waitFor(app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        photo("minutes")

        app.swipeUp()
        app.swipeUp()
        waitFor(app.staticTexts["AIの補足"])
        photo("minutes-end")

        app.buttons["文字起こし"].firstMatch.tap()
        waitFor(app.staticTexts["いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"])
        photo("transcript")

        let search = app.searchFields.firstMatch
        waitFor(search)
        search.tap()
        search.typeText("743")
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '墾田永年私財法と荘園'")).firstMatch)
        photo("search")
    }

    func testEditing() {
        open("議事録")
        waitFor(app.staticTexts["墾田永年私財法と荘園"].firstMatch)
        app.staticTexts["墾田永年私財法と荘園"].firstMatch.tap()
        waitFor(app.buttons["直す"])
        app.buttons["直す"].tap()
        let title = field("題名")
        waitFor(title)
        photo("editor")
        title.tap()
        title.typeText("（復習）")
        app.buttons["保存"].tap()
        waitFor(app.staticTexts["墾田永年私財法と荘園（復習）"].firstMatch)

        // 閉じて開き直しても残っている
        app.terminate()
        app.launch()
        open("議事録")
        waitFor(app.staticTexts["墾田永年私財法と荘園（復習）"].firstMatch)
    }

    func testHomework() {
        open("宿題")
        waitFor(app.staticTexts["実験レポート"])
        photo("homework")
        app.buttons["まだ"].firstMatch.tap()
        waitFor(app.buttons["終わった"].firstMatch)
        app.buttons["足す"].tap()
        let text = field("内容")
        waitFor(text)
        text.tap()
        text.typeText("漢字ドリル")
        app.buttons["保存"].tap()
        waitFor(app.staticTexts["漢字ドリル"])
    }

    func testSettings() {
        open("設定")
        waitFor(app.staticTexts["時間割"])
        photo("settings")
        let pages = [
            ("時間割", "時間割"), ("科目と議事録の項目", "科目と議事録の項目"), ("専門用語の辞書", "専門用語の辞書"),
            ("OpenAI", "OpenAI"), ("ChatGPT、Claude、Manus から読む (MCP)", "MCP"), ("伏せる名前", "伏せる名前"),
        ]
        for (index, page) in pages.enumerated() {
            scroll(to: app.staticTexts[page.0].firstMatch)
            app.staticTexts[page.0].firstMatch.tap()
            waitFor(app.navigationBars[page.1])
            photo("settings-\(index + 1)")
            app.navigationBars[page.1].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
        }
    }

    /// シミュレーターをダークモードにしてから、これだけを動かす
    func testDarkMode() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DARK"] != nil)
        waitFor(app.buttons["光の性質"])
        photo("today-dark")
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        photo("minutes-dark")
    }

    /// 音声の入力がない環境では、理由を出して止まることだけを確かめる
    func testRecording() throws {
        waitFor(app.buttons["録音"].firstMatch)
        let current = app.buttons.matching(identifier: "録音").element(boundBy: 2)
        current.tap()
        if app.alerts["できませんでした"].waitForExistence(timeout: 15) {
            photo("recording-failed")
            throw XCTSkip("音声の入力がない: \(app.alerts.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        waitFor(app.buttons["終える"], 20)
        sleep(4)
        photo("recording")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '大事な所'")).firstMatch.tap()
        waitFor(app.buttons["大事な所 1"])
        app.buttons["一時停止"].tap()
        waitFor(app.staticTexts["一時停止中"])
        app.buttons["再開"].tap()
        waitFor(app.staticTexts["録音中"])
        app.buttons["小さくする"].tap()
        open("議事録")
        photo("recording-bar")

        // 別のアプリに移っても録音が続く
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        app.buttons.matching(NSPredicate(format: "label CONTAINS '録音中'")).firstMatch.tap()
        waitFor(app.buttons["終える"])
        app.buttons["終える"].tap()
        waitFor(app.buttons["録音を終える"])
        app.buttons["録音を終える"].tap()
        XCTAssert(app.buttons["終える"].waitForNonExistence(timeout: 10))
    }
}
