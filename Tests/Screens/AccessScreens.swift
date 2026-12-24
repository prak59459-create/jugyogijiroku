import XCTest

/// 文字を大きくした時と、VoiceOver で使う時に、困る所がないか確かめる
final class AccessScreens: ScreenTest {
    /// 見つかった困る所。1 つずつ直さなくて済むように、最後にまとめて出す。
    private var issues: [String] = []

    /// 遅い Mac では、1 つの試験の時間が足りなくなるので、画面ごとに分ける
    func testAuditToday() throws {
        waitFor(app.buttons["光の性質"])
        try audit("今日")
        check()
    }

    func testAuditMinutes() throws {
        waitFor(app.buttons["光の性質"])
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        try audit("議事録")
        select(app.buttons["文字起こし"].firstMatch, toShow: app.buttons["いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"])
        try audit("文字起こし")
        check()
    }

    func testAuditHomework() throws {
        open("宿題")
        waitFor(homework("実験レポート"))
        try audit("宿題")
        check()
    }

    func testAuditSettings() throws {
        open("設定")
        waitFor(app.staticTexts["時間割"])
        try audit("設定")
        for (row, title) in [("時間割", "時間割"), ("専門用語の辞書", "専門用語の辞書"), ("端末内の AI のモデル", "端末内の AI のモデル"), ("容量", "容量"), ("うまく動かない時", "うまく動かない時")] {
            openSettings(row, title: title)
            try audit(title)
            app.navigationBars[title].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
        }
        check()
    }

    private func check() {
        // CI の記録に 1 つずつ残す
        for issue in issues { XCTContext.runActivity(named: "困る所: \(issue)") { _ in } }
        XCTAssert(issues.isEmpty, "困る所が \(issues.count) 個ある:\n\(issues.joined(separator: "\n"))")
    }

    /// 1 回の検査にかけられる時間は決まっていて、CI の Mac は遅い。種類ごとに分けて行い、終わらなければ、少し待ってやり直す。
    private func audit(_ page: String) throws {
        let kinds: [XCUIAccessibilityAuditType] = [.dynamicType, .elementDetection, .hitRegion, .sufficientElementDescription, .textClipped, .trait]
        for kind in kinds {
            try XCTContext.runActivity(named: "\(page) の検査 \(kind.rawValue)") { _ in
                for turn in 1... {
                    do {
                        try audit(page, for: kind)
                        break
                    } catch {
                        photo("audit-\(page)-\(kind.rawValue)-\(turn)")
                        if turn == 3 { throw error }
                        sleep(10)
                    }
                }
            }
        }
    }

    private func audit(_ page: String, for kind: XCUIAccessibilityAuditType) throws {
        var found: [XCUIAccessibilityAuditIssue] = []
        // 見つけた所の名前を調べるには時間がかかり、検査が時間切れになるので、検査が終わってから調べる
        try app.performAccessibilityAudit(for: kind) { issue in
            found.append(issue)
            return true
        }
        for issue in found.prefix(12) {
            let element = issue.element.map { "\($0.elementType.rawValue)「\($0.label)」\($0.frame)" } ?? "-"
            let line = "\(page): \(issue.compactDescription) \(element)"
            if !issues.contains(line) { issues.append(line) }
        }
        if found.count > 12 { issues.append("\(page): \(found.first?.compactDescription ?? "") などが、ほかに \(found.count - 12) 個") }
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
        waitFor(homework("実験レポート"))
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
