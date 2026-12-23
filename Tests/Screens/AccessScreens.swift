import XCTest

/// 文字を大きくした時と、VoiceOver で使う時に、困る所がないか確かめる
final class AccessScreens: ScreenTest {
    /// 見つかった困る所。1 つずつ直さなくて済むように、最後にまとめて出す。
    private var issues: [String] = []

    func testAudit() throws {
        waitFor(app.buttons["光の性質"])
        try audit("今日")
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        try audit("議事録")
        select(app.buttons["文字起こし"].firstMatch, toShow: app.staticTexts["いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"])
        try audit("文字起こし")
        open("宿題")
        waitFor(app.staticTexts["実験レポート"])
        try audit("宿題")
        open("設定")
        waitFor(app.staticTexts["時間割"])
        try audit("設定")
        for (row, title) in [("時間割", "時間割"), ("専門用語の辞書", "専門用語の辞書"), ("端末内の AI のモデル", "端末内の AI のモデル"), ("容量", "容量"), ("うまく動かない時", "うまく動かない時")] {
            openSettings(row, title: title)
            try audit(title)
            app.navigationBars[title].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
        }
        XCTAssert(issues.isEmpty, "困る所が \(issues.count) 個ある:\n\(issues.joined(separator: "\n"))")
    }

    /// 1 回の検査にかけられる時間は決まっていて、CI の Mac は遅い。種類ごとに分けて行い、終わらなければやり直す。
    private func audit(_ page: String) throws {
        let kinds: [XCUIAccessibilityAuditType] = [.dynamicType, .elementDetection, .hitRegion, .sufficientElementDescription, .textClipped, .trait]
        for kind in kinds {
            for turn in 1... {
                do {
                    try audit(page, for: kind)
                    break
                } catch {
                    if turn == 4 { throw error }
                }
            }
        }
    }

    private func audit(_ page: String, for kind: XCUIAccessibilityAuditType) throws {
        try app.performAccessibilityAudit(for: kind) { [self] issue in
            let element = issue.element.map { "\($0.elementType.rawValue)「\($0.label)」\($0.frame)" } ?? "-"
            let line = "\(page): \(issue.compactDescription) \(element)"
            if !issues.contains(line) { issues.append(line) }
            return true
        }
    }

    /// 文字をいちばん大きくしても、大事なボタンが押せる
    func testLargeText() throws {
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch()
        waitFor(app.staticTexts["数学"].firstMatch)
        photo("large-today")
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["要点"])
        photo("large-minutes")
        XCTAssert(app.buttons["直す"].isHittable && app.buttons["再生"].isHittable)
        open("宿題")
        waitFor(app.staticTexts["実験レポート"])
        photo("large-homework")
        open("設定")
        scroll(to: app.staticTexts["専門用語の辞書"])
        photo("large-settings")

        open("今日")
        try startRecording()
        photo("large-recording")
        XCTAssert(app.buttons["一時停止"].isHittable)
        finishRecording()
    }
}
