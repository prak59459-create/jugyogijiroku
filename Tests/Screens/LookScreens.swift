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
            openWardrobe()
            let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", design.name + "。")).firstMatch
            choose(card, "「\(design.name)」に着せかえられない")
            photo("look-\(design.id)-wardrobe")
            app.navigationBars["着せかえ"].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
            try photos("look-\(design.id)-settings")
            try tour(design.id)
        }
    }

    /// 「昼と夜」で選んだ色になる。「iPad に合わせる」なら、iPad を夜にすると、夜の色に変わる。
    func testTone() throws {
        open("宿題")
        checkTitle("宿題")
        openWardrobe()
        choose(app.buttons["昼"].firstMatch, "「昼」を選べない")
        let day = brightness("昼")
        choose(app.buttons["夜"].firstMatch, "「夜」を選べない")
        check(isNight: true, day, "「夜」を選んでも、夜の色にならない")
        // 裏に隠れていたページも変わる
        open("宿題")
        checkTitle("宿題")
        openWardrobe()
        choose(app.buttons["iPad に合わせる"].firstMatch, "「iPad に合わせる」を選べない")
        check(isNight: false, day, "iPad に合わせても、昼の色にならない")
        try turnSystem("dark")
        check(isNight: true, day, "iPad を夜にしても、夜の色にならない")
        try turnSystem("light")
        check(isNight: false, day, "iPad を昼に戻しても、昼の色にならない")
    }

    private func check(isNight: Bool, _ day: Int, _ problem: String, line: UInt = #line) {
        var now = 0
        for _ in 0..<10 {
            now = brightness("昼と夜")
            if (now < day / 2) == isNight { return }
            sleep(1)
        }
        XCTFail("\(problem)（昼の明るさ \(day)、今 \(now)）", line: line)
    }

    /// iPad の昼と夜を切り替える。Tests/ci/screens.sh が、ファイルを見つけて切り替え、終わると消す。
    private func turnSystem(_ tone: String, line: UInt = #line) throws {
        let request = try XCTUnwrap(folder) + "/" + tone
        FileManager.default.createFile(atPath: request, contents: nil)
        for _ in 0..<30 where FileManager.default.fileExists(atPath: request) { sleep(1) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: request), "iPad の昼と夜を切り替えられない", line: line)
        sleep(2)
    }

    private func openWardrobe() {
        open("設定")
        // 前に開いたままのこともある
        if app.navigationBars["着せかえ"].waitForExistence(timeout: 3) { return }
        waitFor(app.navigationBars["設定"])
        openSettings("着せかえ", title: "着せかえ")
    }

    private func choose(_ choice: XCUIElement, _ problem: String, line: UInt = #line) {
        scroll(to: choice)
        choice.tap()
        for _ in 0..<10 where !choice.isSelected { sleep(1) }
        XCTAssert(choice.isSelected, problem, line: line)
    }

    /// 画面の題が、背景に溶けていない
    private func checkTitle(_ name: String, line: UInt = #line) {
        let title = app.navigationBars[name].staticTexts[name].firstMatch
        waitFor(title, line: line)
        var difference = 0
        for _ in 0..<5 {
            difference = contrast(of: title)
            if difference > 90 { return }
            sleep(1)
        }
        XCTFail("「\(name)」の題が読めない（字と背景の明るさの差 \(difference)）", line: line)
    }

    /// 今の画面の、昼と夜の写真。iPad を夜にしてから、夜の色に変わり終わるまで待つ。
    private func photos(_ name: String) throws {
        photo(name)
        let day = brightness(name)
        try turnSystem("dark")
        for _ in 0..<15 where brightness("夜") > day * 9 / 10 { sleep(1) }
        XCTAssertLessThanOrEqual(brightness("夜"), day * 9 / 10, "\(name) が、夜の色にならない")
        sleep(1)
        photo(name + "-night")
        try turnSystem("light")
        for _ in 0..<15 where brightness("昼") < day * 19 / 20 { sleep(1) }
    }

    /// 主な画面を回って、写真を残す
    private func tour(_ design: String) throws {
        open("今日")
        waitFor(app.staticTexts["数学"].firstMatch)
        sleep(2)
        try photos("look-\(design)-today")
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
        try photos("look-\(design)-minutes")

        for (tab, name) in [("宿題", "homework"), ("勉強", "study")] {
            open(tab)
            sleep(1)
            checkTitle(tab)
            try photos("look-\(design)-\(name)")
        }

        open("今日")
        try startRecording()
        // どのデザインでも、「録音」の 3 つめが、今の授業のもの
        waitFor(find("label BEGINSWITH %@", "数学"))
        app.buttons["大事な所 0"].tap()
        waitFor(app.buttons["大事な所 1"])
        sleep(3)
        try photos("look-\(design)-recording")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        photo("look-\(design)-recording-tall")
        XCUIDevice.shared.orientation = .landscapeLeft
        finishRecording()
    }
}
