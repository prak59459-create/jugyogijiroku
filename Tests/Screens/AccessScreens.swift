import UIKit
import XCTest

/// 文字を大きくした時と、VoiceOver で使う時に、困る所がないか確かめる
final class AccessScreens: ScreenTest {
    /// 見つかった困る所。1 つずつ直さなくて済むように、最後にまとめて出す。
    private var issues: [String] = []

    /// 遅い Mac では、1 つの試験の時間が足りなくなるので、画面ごとに分ける
    /// 「今日」は知らせと授業の行が多い。金曜から日曜は今週のまとめの知らせも増えて、切れた文の検査が終わらない。
    func testAuditToday() throws {
        waitFor(app.buttons["光の性質"])
        audit("今日", hasManyRows: true)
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
        var found = try find(kind)
        if kind == .textClipped, !found.isEmpty {
            // 文字を大きくして調べるので、画面の下の端に隠れた文も、切れたとされる。少し送っても見つかるものだけが、本当に切れている。
            app.swipeUp()
            let again = Set(try find(kind).map(\.text))
            found.removeAll { !again.contains($0.text) }
        }
        for item in found where !issues.contains("\(page): \(item.line)") { issues.append("\(page): \(item.line)") }
    }

    /// 見つけた所の文と、記録に残す 1 行
    private func find(_ kind: XCUIAccessibilityAuditType) throws -> [(text: String, line: String)] {
        var found: [XCUIAccessibilityAuditIssue] = []
        // 見つけた所の名前を調べるには時間がかかり、検査が時間切れになるので、検査が終わってから調べる
        try app.performAccessibilityAudit(for: kind) { issue in
            found.append(issue)
            return true
        }
        return found.prefix(12).map { issue in
            let text = issue.element?.label ?? "-", place = issue.element.map { "\($0.elementType.rawValue) \($0.frame)" } ?? ""
            return (text, "\(issue.compactDescription)「\(text)」\(place)（全部で \(found.count) 個）")
        }
    }

    /// 文字の大きさの設定が、どの文にも効き、いちばん大きくしても途中で切れない。
    /// XCTest の検査（.dynamicType）は、行の多い画面では決まった時間の中で終わらない。ふつうの大きさと、いちばん大きい時で開いて、同じ文の枠を比べる。
    func testTextSizes() throws {
        let usual = try texts(at: "UICTContentSizeCategoryL", screens: 2)
        let largest = try texts(at: "UICTContentSizeCategoryAccessibilityXXXL", screens: 5)
        var compared = 0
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
                let results = (large.frames[text] ?? []).compactMap { isCut(text, $0, usual: sizes) }
                if !results.isEmpty { compared += 1 }
                if results.contains(true) { issues.append("\(page): 文が切れている「\(text)」\(sizes) → \(large.frames[text] ?? [])") }
            }
        }
        if compared < 30 { issues.append("切れていないか比べられた文が \(compared) 個しかない") }
        check()
    }

    /// 画面に見えた文
    private struct Shown {
        /// 文とボタンの高さ。同じ文が何度か出たら、いちばん高いもの。
        var heights: [String: CGFloat] = [:]
        /// 文の枠
        var frames: [String: [CGSize]] = [:]
    }

    /// 文字の種類ごとの、ふつうの大きさと、いちばん大きい時の字
    private static let fonts: [(usual: UIFont, largest: UIFont)] = {
        let all: [UIFont.TextStyle] = [.caption2, .caption1, .footnote, .subheadline, .callout, .body, .title3, .title2, .title1, .largeTitle]
        return all.map { style in
            let usual = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
            let largest = UIFont.preferredFont(
                forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge))
            return (usual, largest)
        }
    }()

    /// いちばん大きい時の枠に、文が入りきらない。ふつうの大きさの枠から、字の種類と行の数を見分け、要る幅を求めて比べる。
    /// 枠の中に絵や余白がある時は、文の幅が分からないので nil。
    private func isCut(_ text: String, _ large: CGSize, usual: [CGSize]) -> Bool? {
        func width(_ font: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        var results: [Bool] = []
        for size in usual {
            for font in Self.fonts {
                // 日本語の文は、行の間が少しあく
                let rows = max(1, (size.height / font.usual.lineHeight).rounded()), gap = size.height - rows * font.usual.lineHeight
                guard gap > -0.7, gap < 0.7 + (rows - 1) * 2.5 else { continue }
                let natural = width(font.usual)
                // 太字は、少し広い
                guard natural > 0, size.width < natural * 1.07 + 1 else { continue }
                // 2 行以上の時は、その行の数になる長さの文だけを比べる。終わりの行の幅は分からないので、その前の行までを要る幅とする。
                guard rows == 1 || ((rows - 1) * 0.85...rows * 1.1).contains(natural / size.width) else { continue }
                let needed = size.width * max(1, (rows - 1) * 0.9)
                let lines = max(1, (large.height / font.largest.lineHeight).rounded())
                // 枠に合わせて小さくした文字
                let shrink = min(1, large.height / (lines * font.largest.lineHeight))
                results.append(needed * width(font.largest) / natural * shrink > large.width * lines * 1.04 + 4)
            }
        }
        // 同じ文が、違う大きさの字で出ていることもある
        return results.isEmpty ? nil : !results.contains(false)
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
            // いくつかの文をまとめた枠は、行の数が文と合わない
            let isSingle = !element.children.contains { $0.elementType == .staticText }
            if element.elementType == .staticText, isSingle { found.frames[text, default: []].append(size) }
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
