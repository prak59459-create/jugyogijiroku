import XCTest

/// アプリを実際に操作し、画面の写真を残す
final class Screens: ScreenTest {
    func testToday() {
        waitFor(app.staticTexts["数学"].firstMatch)
        waitFor(app.buttons["光の性質"])
        waitFor(homework("実験レポート"))
        waitFor(app.staticTexts["国語の録音が途中で止まりました"])
        photo("today")
        XCUIDevice.shared.orientation = .portrait
        photo("today-portrait")

        app.buttons["ここまでで終える"].tap()
        XCTAssert(app.staticTexts["国語の録音が途中で止まりました"].waitForNonExistence(timeout: 30))
    }

    /// 「ファイル」に置いてある音声（CI で入れておく）を取り込み、今の授業として並ぶことを確かめる
    func testImporting() {
        let start = app.buttons["ボイスメモの録音を取り込む"]
        scroll(to: start)
        photo("today-import")
        start.tap()

        // ファイルを選ぶ画面は別のアプリが出すので、シミュレーターの言葉になる
        let place = find("label == %@ OR label == %@", "On My iPad", "このiPad内")
        let file = find("label BEGINSWITH %@", "memo-recording")
        if !file.waitForExistence(timeout: 20), place.waitForExistence(timeout: 20) { place.tap() }
        waitFor(file)
        photo("import-files")
        file.tap()
        let open = app.buttons.matching(NSPredicate(format: "label == 'Open' OR label == '開く'")).firstMatch
        if open.waitForExistence(timeout: 15) { open.tap() }

        waitFor(app.navigationBars["録音を取り込む"])
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'memo-recording'")).firstMatch)
        photo("import")
        let save = app.buttons["取り込む"]
        // 時間割から科目が決まっているので、そのまま取り込める
        XCTAssert(save.isEnabled)
        save.tap()
        XCTAssert(app.navigationBars["録音を取り込む"].waitForNonExistence(timeout: 30))
        allowSpeech()
        photo("imported")
    }

    func testMinutes() throws {
        waitFor(app.buttons["光の性質"])
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        photo("minutes")

        app.swipeUp()
        app.swipeUp()
        waitFor(app.staticTexts["AIの補足"])
        photo("minutes-end")
        // AI が考えたことは、たたんである
        let thinking = find("label == %@", "AI が考えたこと")
        scroll(to: thinking)
        thinking.tap()
        scroll(to: app.staticTexts["凸レンズ。定規がいる。"])
        photo("minutes-thinking")

        select(app.buttons["文字起こし"].firstMatch, toShow: app.buttons["いい質問ですね。一つ一つの光は反射の法則どおりに反射しています。"])
        photo("transcript")
        // 声で見分けた人が違う時は、同じ声の発言をまとめて直せる
        let student = app.buttons["生徒2"].firstMatch
        scroll(to: student)
        student.tap()
        let fix = app.buttons["生徒2の発言は、全部先生"]
        waitFor(fix)
        photo("transcript-voices")
        fix.tap()
        XCTAssert(student.waitForNonExistence(timeout: 30))

        try search("743", photo: "search")
        app.buttons["検索の文字を消す"].tap()
        waitFor(app.cells.staticTexts["光の性質"])
        try press("hide")

        // 縦にすると、一覧は議事録の上に重なる。キーを押しても閉じない
        XCUIDevice.shared.orientation = .portrait
        let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'サイドバーを'")).firstMatch
        waitFor(list)
        photo("minutes-portrait")
        let box = field("議事録と文字起こしを検索")
        if !(box.exists && box.isHittable) { list.tap() }
        try search("743", photo: "search-portrait")
    }

    /// 一覧の検索欄に打ち、社会の議事録だけが残ることを確かめる
    private func search(_ words: String, photo name: String) throws {
        let box = field("議事録と文字起こしを検索")
        waitFor(box)
        box.tap()
        try enter(words, as: words)
        XCTAssert(app.cells.staticTexts["光の性質"].waitForNonExistence(timeout: 30))
        waitFor(app.cells.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '墾田永年私財法と荘園'")).firstMatch)
        XCTAssertEqual(box.value as? String, words)
        photo(name)
    }

    func testEditing() throws {
        open("議事録")
        waitFor(app.staticTexts["墾田永年私財法と荘園"].firstMatch)
        app.staticTexts["墾田永年私財法と荘園"].firstMatch.tap()
        waitFor(app.buttons["直す"])
        app.buttons["直す"].tap()
        let title = field("題名")
        waitFor(title)
        photo("editor")
        title.tap()
        try press("romaji")
        try enter("fukusyuu", as: "ふくしゅう")
        choose("復習")
        app.buttons["保存"].tap()
        waitFor(app.staticTexts["墾田永年私財法と荘園復習"].firstMatch)

        // 閉じて開き直しても残っている
        app.terminate()
        launch()
        open("議事録")
        waitFor(app.staticTexts["墾田永年私財法と荘園復習"].firstMatch)
    }

    func testHomework() throws {
        open("宿題")
        waitFor(homework("実験レポート"))
        photo("homework")
        app.buttons["まだ"].firstMatch.tap()
        waitFor(app.buttons["終わった"].firstMatch)
        app.buttons["足す"].tap()
        let text = field("内容")
        waitFor(text)
        text.tap()
        try press("romaji")
        try enter("waーku", as: "わーく")
        choose("ワーク")
        app.buttons["保存"].tap()
        waitFor(homework("ワーク"))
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
            openSettings(page.0, title: page.1)
            photo("settings-\(index + 1)")
            app.navigationBars[page.1].buttons.firstMatch.tap()
            waitFor(app.navigationBars["設定"])
        }
    }

    /// 録音のしかた、置き場所テスト、ショートカットの作り方
    func testRecordingSettings() {
        open("設定")
        openSettings("録音のしかた", title: "録音のしかた")
        waitFor(app.staticTexts["授業が始まる時"])
        photo("recording-settings")
        openSettings("置き場所テスト", title: "置き場所テスト")
        waitFor(app.buttons["試す"].firstMatch)
        photo("placement")
        app.navigationBars["置き場所テスト"].buttons.firstMatch.tap()
        waitFor(app.navigationBars["録音のしかた"])
        openSettings("ショートカットで取り込む", title: "ショートカットで取り込む")
        photo("shortcut")
    }

    /// シミュレーターをダークモードにしてから、これだけを動かす
    func testDarkMode() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DARK"] != nil)
        waitFor(app.buttons["光の性質"])
        photo("today-dark")
        XCTAssertLessThan(brightness("夜"), 110, "iPad が夜の時に開いても、夜の色にならない")
        scroll(to: app.buttons["光の性質"])
        app.buttons["光の性質"].tap()
        waitFor(app.staticTexts["質疑応答"])
        photo("minutes-dark")
    }

    /// 音声の入力がない環境では、理由を出して止まることだけを確かめる
    func testRecording() throws {
        try startRecording()
        sleep(4)
        photo("recording")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '大事な所'")).firstMatch.tap()
        waitFor(app.buttons["大事な所 1"])
        app.buttons["テスト 0"].tap()
        waitFor(app.buttons["テスト 1"])
        photo("recording-marks")
        app.buttons["一時停止"].tap()
        waitFor(app.staticTexts["一時停止中"])
        app.buttons["再開"].tap()
        waitFor(app.staticTexts["録音中"])
        app.buttons["小さくする"].tap()
        open("議事録")
        photo("recording-bar")

        // 別のアプリに移ると止まり、戻ると続きから録る
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        let bar = app.buttons.matching(NSPredicate(format: "label CONTAINS '録音中'")).firstMatch
        waitFor(bar)
        bar.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'アプリを離れていた'")).firstMatch)
        photo("recording-resumed")
        finishRecording()
    }
}
