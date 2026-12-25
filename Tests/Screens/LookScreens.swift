import XCTest

/// 着せかえのどのデザインでも、画面が崩れず、同じように使えることを確かめる
final class LookScreens: ScreenTest {
    private static let designs = [("note", "ノート"), ("board", "黒板"), ("station", "駅"), ("stars", "星図"), ("tape", "カセット"), ("ink", "墨")]

    /// 確かめるデザイン。決めなければ全部。
    private var chosen: [(id: String, name: String)] {
        let wanted = (ProcessInfo.processInfo.environment["DESIGNS"] ?? "").split(separator: " ").map(String.init)
        return LookScreens.designs.filter { wanted.isEmpty || wanted.contains($0.0) }.map { (id: $0.0, name: $0.1) }
    }

    func testWardrobe() throws {
        for design in chosen {
            wear(design.name)
            photo("look-\(design.id)-wardrobe")
            app.navigationBars["着せかえ"].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
            photo("look-\(design.id)-settings")
            try tour(design.id)
            night(design.id)
        }
    }

    /// 「昼と夜」が「自動」なら、iPad を夜にすると、夜の色になる
    func testFollowsTheSystem() {
        let day = brightness("昼")
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        sleep(4)
        photo("look-system-night")
        let first = brightness("夜")
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.activate()
        sleep(3)
        photo("look-system-settings")
        app.activate()
        sleep(4)
        photo("look-system-back")
        let second = brightness("戻った後")
        XCTAssertLessThan(max(first, second), day / 2, "昼 \(day)、夜 \(first)、戻った後 \(second)、iPad の設定 \(XCUIDevice.shared.appearance.rawValue)")
    }

    private func openWardrobe() {
        open("設定")
        if app.navigationBars["設定"].waitForExistence(timeout: 20) { openSettings("着せかえ", title: "着せかえ") }
    }

    /// 設定の「着せかえ」で選ぶ
    private func wear(_ name: String) {
        openWardrobe()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + "。")).firstMatch
        scroll(to: card)
        card.tap()
        for _ in 0..<10 where !card.isSelected { sleep(1) }
        XCTAssert(card.isSelected, "「\(name)」に着せかえられない")
    }

    /// 設定の「昼と夜」を選ぶ
    private func tone(_ name: String) {
        openWardrobe()
        let choice = app.buttons[name].firstMatch
        scroll(to: choice)
        choice.tap()
        for _ in 0..<10 where !choice.isSelected { sleep(1) }
        XCTAssert(choice.isSelected, "「\(name)」を選べない")
        app.navigationBars["着せかえ"].buttons.firstMatch.tap()
        waitFor(app.navigationBars["設定"])
    }

    /// 夜の色でも、主な画面を写す
    private func night(_ design: String) {
        tone("夜")
        defer { tone("昼") }
        for (tab, name) in [("今日", "today"), ("議事録", "minutes"), ("宿題", "homework"), ("設定", "settings")] {
            open(tab)
            sleep(2)
            photo("look-\(design)-\(name)-night")
        }
    }

    /// 主な画面を回って、写真を残す
    private func tour(_ design: String) throws {
        open("今日")
        waitFor(app.staticTexts["数学"].firstMatch)
        sleep(2)
        photo("look-\(design)-today")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        photo("look-\(design)-today-tall")
        XCUIDevice.shared.orientation = .landscapeLeft

        open("議事録")
        let lesson = app.cells.staticTexts["光の性質"].firstMatch
        waitFor(lesson)
        lesson.tap()
        waitFor(app.staticTexts["要点"])
        sleep(1)
        photo("look-\(design)-minutes")

        for (tab, name) in [("宿題", "homework"), ("勉強", "study")] {
            open(tab)
            sleep(1)
            photo("look-\(design)-\(name)")
        }

        open("今日")
        try startRecording()
        app.buttons["大事な所 0"].tap()
        waitFor(app.buttons["大事な所 1"])
        sleep(3)
        photo("look-\(design)-recording")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        photo("look-\(design)-recording-tall")
        XCUIDevice.shared.orientation = .landscapeLeft
        finishRecording()
    }
}
