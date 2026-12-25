import XCTest

/// Groq に議事録を書かせ、考えている途中と書いている途中が見えることを確かめる。
/// Groq の代わりに、CI の Mac の中で Tests/ci/groq_server.py が返事をする。
final class GroqScreens: ScreenTest {
    func testWriting() throws {
        open("設定")
        openSettings("Groq", title: "Groq")
        let key = app.secureTextFields.firstMatch
        waitFor(key)
        key.tap()
        try enter("gsktest1", as: "gsktest1")
        photo("groq-key")
        app.buttons["保存"].tap()
        waitFor(app.buttons["消す"])
        turn("録音の後の議事録を Groq で作る", on: true)
        photo("groq-settings")

        open("今日")
        let lesson = app.buttons["光の性質"]
        scroll(to: lesson)
        lesson.tap()
        for name in ["その他", "議事録を作り直す", "Groq"] {
            let button = app.buttons[name].firstMatch
            waitFor(button)
            button.tap()
        }

        // 無料の枠では一度に送れないので、分けて読む
        waitFor(find("label == %@", "文字起こしの 1/2 を読む"))
        sleep(5)
        photo("groq-reading")
        waitFor(find("label BEGINSWITH %@", "また送れるようになるまで待っています"))
        photo("groq-waiting")
        let status = find("label BEGINSWITH %@", "議事録を書いています")
        waitFor(status, 120)
        sleep(5)
        photo("groq-writing")
        XCTAssert(status.waitForNonExistence(timeout: 120))
        waitFor(app.staticTexts["物が見えるのは、光源の光が物に当たり、反射した光が目に入るから。"])
        photo("groq-minutes")

        // 書き終えた後も、考えたことを読み返せる
        let thinking = find("label == %@", "AI が考えたこと")
        scroll(to: thinking)
        thinking.tap()
        waitFor(find("label == %@", "文字起こしの 2/2 を読む"))

        open("設定")
        app.buttons["消す"].tap()
        waitFor(app.secureTextFields.firstMatch)
    }
}
