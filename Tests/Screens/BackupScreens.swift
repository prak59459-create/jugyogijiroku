import XCTest

/// アプリの外に保存し、入れ直した時に戻す。
/// 名前の順で testEditing より先に動くので、そこで直した議事録も写される。写しの中身は Tests/ci/screens.sh で確かめる。
final class BackupScreens: ScreenTest {
    private let isRestoring = ProcessInfo.processInfo.environment["RESTORE"] != nil

    func testChoosingFolder() throws {
        try XCTSkipIf(isRestoring)
        waitFor(app.staticTexts["データの保存先を選んでください"])
        photo("backup-notice")
        chooseFolder()
        open("設定")
        scroll(to: find("label CONTAINS %@", "このiPad内 › 授業議事録"))
        scroll(to: find("label CONTAINS %@", "最後に保存"))
        photo("backup-settings")
    }

    /// アプリを消して入れ直してから、これだけを動かす
    func testRestoring() throws {
        try XCTSkipUnless(isRestoring)
        XCTAssertFalse(app.buttons["光の性質"].exists)
        chooseFolder()
        waitFor(app.buttons["光の性質"], 120)
        waitFor(homework("実験レポート"))
        photo("restored")
        open("議事録")
        waitFor(app.staticTexts["墾田永年私財法と荘園復習"].firstMatch)
        open("勉強")
        scroll(to: find("label BEGINSWITH %@", "理科のテスト（"))
        open("設定")
        scroll(to: find("label CONTAINS %@", "最後に保存"))
    }

    private func chooseFolder() {
        let title = app.staticTexts["データの保存先を選んでください"]
        waitFor(title)
        app.buttons["保存先を選ぶ"].firstMatch.tap()

        // フォルダを選ぶ画面は別のアプリが出すので、シミュレーターの言葉になる
        let open = app.buttons.matching(NSPredicate(format: "label == 'Open' OR label == '開く'")).firstMatch
        waitFor(open)
        let name = NSPredicate(format: "label == 'On My iPad' OR label == 'このiPad内'")
        let row = app.cells.containing(name).firstMatch
        let place = row.exists ? row : app.descendants(matching: .any).matching(name).firstMatch
        waitFor(place)
        place.tap()
        sleep(3)
        photo("backup-folder")
        XCTAssert(open.isEnabled)
        open.tap()
        XCTAssert(title.waitForNonExistence(timeout: 60))
    }
}
