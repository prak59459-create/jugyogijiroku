import UIKit
import XCTest

/// 文字を大きくした時と、VoiceOver で使う時に、困る所がないか確かめる
final class AccessScreens: ScreenTest {
    /// 見つかった困る所。1 つずつ直さなくて済むように、最後にまとめて出す。
    private var issues: [String] = []

    /// 遅い Mac では、1 つの試験の時間が足りなくなるので、画面ごとに分ける
    func testAuditToday() throws {
        waitFor(app.buttons["光の性質"])
        audit("今日")
        check()
    }

    func testAuditMinutes() {
        waitFor(app.buttons["光の性質"])
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        audit("議事録", hasManyRows: true)
        select(app.buttons["文字起こし"].firstMatch, toShow: app.buttons["いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"])
        audit("文字起こし", hasManyRows: true)
        check()
    }

    func testAuditHomework() {
        open("宿題")
        waitFor(homework("実験レポート"))
        audit("宿題")
        check()
    }

    func testAuditSettings() {
        open("設定")
        waitFor(app.staticTexts["時間割"])
        audit("設定")
        for (row, title) in [("時間割", "時間割"), ("専門用語の辞書", "専門用語の辞書"), ("端末内の AI のモデル", "端末内の AI のモデル"), ("容量", "容量"), ("うまく動かない時", "うまく動かない時")] {
            openSettings(row, title: title)
            audit(title, hasManyRows: title == "時間割")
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
    /// 切れた文の検査（.textClipped）は、文字をいちばん大きくするまで何度も並べ直すので、行の多い画面では、やり直しても終わらない。その画面は testTextSizes で確かめる。
    private func audit(_ page: String, hasManyRows: Bool = false) {
        // 文字の大きさ（.dynamicType）も testTextSizes で確かめる
        var kinds: [XCUIAccessibilityAuditType] = [.elementDetection, .hitRegion, .sufficientElementDescription, .trait]
        if !hasManyRows { kinds.append(.textClipped) }
        for kind in kinds {
            XCTContext.runActivity(named: "\(page) の検査 \(kind.rawValue)") { _ in
                for turn in 1...3 {
                    do {
                        try audit(page, for: kind)
                        break
                    } catch {
                        photo("audit-\(page)-\(kind.rawValue)-\(turn)")
                        // 残りの検査も行って、困る所をまとめて出す
                        if turn == 3 { issues.append("\(page): 検査 \(kind.rawValue) が終わらない: \(error.localizedDescription)") }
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

    /// 文字の大きさの設定が、どの文にも効き、いちばん大きくしても途中で切れない。
    /// XCTest の検査（.dynamicType）は、行の多い画面では決まった時間の中で終わらない。ふつうの大きさと、いちばん大きい時で開いて、同じ文の枠を比べる。
    func testTextSizes() throws {
        let usual = try texts(at: "UICTContentSizeCategoryL", screens: 2)
        let largest = try texts(at: "UICTContentSizeCategoryAccessibilityXXXL", screens: 5)
        for (page, shown) in usual.sorted(by: { $0.key < $1.key }) {
            let large = largest[page] ?? Shown(), both = shown.heights.filter { large.heights[$0.key] != nil }
            // 上のバーの 5 つは、どの画面にもある
            if both.count < 8 { issues.append("\(page): 比べられた文が \(both.count) 個しかない") }
            for (text, height) in both.sorted(by: { $0.key < $1.key }) {
                // 押しやすいように高さを 44 にしたボタンの中の小さい文字は、枠の高さがあまり変わらない
                let least = abs(height - 44) < 1 ? 1.1 : 1.3
                guard let new = large.heights[text], new < height * least else { continue }
                issues.append("\(page): 文字が大きくならない「\(text)」\(height) → \(new)")
            }
            for (text, sizes) in shown.frames.sorted(by: { $0.key < $1.key }) {
                guard let cut = large.frames[text]?.first(where: { isCut($0, usual: sizes) }) else { continue }
                issues.append("\(page): 文が切れている「\(text)」\(sizes[0]) → \(cut)")
            }
        }
        check()
    }

    /// 画面に見えた文
    private struct Shown {
        /// 文とボタンの高さ。同じ文が何度か出たら、いちばん高いもの。
        var heights: [String: CGFloat] = [:]
        /// 文の枠
        var frames: [String: [CGSize]] = [:]
    }

    /// 文字の種類ごとの、1 行の高さと、いちばん大きい時に文字が何倍になるか
    private static let styles: [(line: CGFloat, largest: CGFloat, scale: CGFloat)] = {
        let all: [UIFont.TextStyle] = [.caption2, .caption1, .footnote, .subheadline, .callout, .body, .title3, .title2, .title1, .largeTitle]
        return all.map { style in
            let usual = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
            let largest = UIFont.preferredFont(
                forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge))
            return (usual.lineHeight, largest.lineHeight, largest.pointSize / usual.pointSize)
        }
    }()

    /// いちばん大きい時の枠に、文が入りきらない。ふつうの大きさで 1 行に収まっている時の幅から、要る幅を求めて比べる。
    private func isCut(_ large: CGSize, usual: [CGSize]) -> Bool {
        var needs: [Bool] = []
        for size in usual {
            for style in Self.styles where abs(style.line - size.height) < 0.7 {
                let lines = max(1, (large.height / style.largest).rounded())
                // 枠に合わせて小さくした文字
                let shrink = min(1, large.height / (lines * style.largest))
                needs.append(size.width * style.scale * shrink > large.width * lines * 1.06)
            }
        }
        return !needs.isEmpty && !needs.contains(false)
    }

    /// 画面ごとの、見えた文とボタン。1 画面ずつ下へ送りながら集める。
    private func texts(at size: String, screens: Int) throws -> [String: Shown] {
        app.terminate()
        let option = "-UIPreferredContentSizeCategoryName"
        app.launchArguments = Array(app.launchArguments.prefix { $0 != option }) + [option, size]
        launch()
        var found: [String: Shown] = [:]
        func collect(_ page: String) throws {
            photo("size-\(size.dropFirst(23))-\(page)")
            for screen in 0..<screens {
                if screen > 0 { app.swipeUp() }
                read(try app.snapshot(), into: &found[page, default: Shown()])
            }
        }
        waitFor(app.staticTexts["数学"].firstMatch)
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["要点"])
        try collect("議事録")
        app.buttons["文字起こし"].firstMatch.tap()
        waitFor(find("label BEGINSWITH %@", "声で、先生と生徒2人に分けました"))
        try collect("文字起こし")
        open("宿題")
        waitFor(homework("単語テストの直し"))
        try collect("宿題")
        open("勉強")
        try collect("勉強")
        open("設定")
        openSettings("時間割", title: "時間割")
        try collect("時間割")
        app.navigationBars["時間割"].buttons.firstMatch.tap()
        waitFor(app.navigationBars["設定"])
        try collect("設定")
        open("今日")
        try collect("今日")
        return found
    }

    private func read(_ element: any XCUIElementSnapshot, into found: inout Shown) {
        // iPadOS が出す帯や、時刻と数を選ぶ欄は、文字の大きさをあまり変えない決まり
        let fixed: Set<XCUIElement.ElementType> = [.navigationBar, .toolbar, .statusBar, .segmentedControl, .datePicker, .picker, .stepper, .keyboard]
        if fixed.contains(element.elementType) { return }
        let text = element.label, size = element.frame.size
        if !text.isEmpty, element.elementType == .staticText || element.elementType == .button {
            found.heights[text] = max(found.heights[text] ?? 0, size.height)
            if element.elementType == .staticText { found.frames[text, default: []].append(size) }
        }
        for child in element.children { read(child, into: &found) }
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
