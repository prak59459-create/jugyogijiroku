import CoreGraphics
import XCTest

/// Swift Playground では iPad のキーボードが出ないことがあるので、アプリの中のキーボードだけで打てることを確かめる
final class KeyboardScreens: ScreenTest {
    /// ローマ字で打ち、空白のキーと候補の両方で漢字にする
    func testJapanese() throws {
        open("設定")
        openSettings("科目と議事録の項目", title: "科目と議事録の項目")
        let name = field("科目を足す")
        scroll(to: name)
        name.tap()
        try press("romaji")
        try enter("ongaku", as: "おんがく")
        waitFor(find("identifier BEGINSWITH 'candidate-' AND label == %@", "音楽"))
        photo("keyboard-romaji")
        XCTAssertEqual(name.value as? String, "おんがく")
        try press("space")
        XCTAssertEqual(name.value as? String, "音楽")
        // 1 回目で変換を決め、2 回目で入力欄に伝わる
        try press("enter", "enter")
        waitFor(find("label BEGINSWITH %@", "音楽"))

        scroll(to: name)
        name.tap()
        try enter("bijutsu", as: "びじゅつ")
        choose("美術")
        try press("delete")
        XCTAssertEqual(name.value as? String, "美")
        try enter("jutu", as: "じゅつ")
        choose("術")
        app.buttons["足す"].firstMatch.tap()
        waitFor(find("label BEGINSWITH %@", "美術"))
    }

    /// サーバーにつなぐ時の URL とパスワード
    func testAddress() throws {
        open("設定")
        openSettings("ChatGPT、Claude、Manus から読む (MCP)", title: "MCP")
        let address = field("サーバーの URL")
        waitFor(address)
        address.tap()
        try enter("https://a-1.dev", as: "https://a-1.dev")
        photo("keyboard-letters")
        XCTAssertEqual(address.value as? String, "https://a-1.dev")
        XCTAssertFalse(app.buttons["つなぐ"].isEnabled)

        let password = app.secureTextFields.firstMatch
        password.tap()
        try press("shift", "a", "b", "1", "numbers")
        try press("@")
        XCTAssertEqual((password.value as? String)?.count, 4)
        XCTAssert(app.buttons["つなぐ"].isEnabled)
        try press("hide")
        XCTAssert(find("identifier == %@", "key-delete").waitForNonExistence(timeout: 20))
    }

    /// シートの中でも、フリックで打てる
    func testFlick() throws {
        open("宿題")
        app.buttons["足す"].tap()
        waitFor(field("内容"))
        field("内容").tap()
        try press("flick")
        // お、ん、と、゛、く
        try flick("あ", CGVector(dx: 0, dy: 50))
        try flick("わ", CGVector(dx: 0, dy: -50))
        try flick("た", CGVector(dx: 0, dy: 50))
        try press("modify")
        try flick("か", CGVector(dx: 0, dy: -50))
        photo("keyboard-flick")
        // 横に送っただけでは、選んだことにならない
        let near = find("identifier == %@", "candidate-1"), place = near.frame.minX
        slideCandidates(-300)
        XCTAssertLessThan(near.frame.minX, place)
        waitFor(field(holding: "おんどく"))
        for _ in 0..<3 where near.frame.minX < place { slideCandidates(300) }
        XCTAssertEqual(near.frame.minX, place, accuracy: 1)
        choose("音読")
        try press("romaji")
        app.buttons["保存"].tap()
        waitFor(app.staticTexts["音読"])
    }

    /// 画面の下にある入力欄も、キーボードに隠れない
    func testMemo() throws {
        open("議事録")
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '墾田永年私財法と荘園'")).firstMatch
        waitFor(title)
        title.tap()
        let empty = field("ここに書いた文は青い字で残ります")
        scroll(to: empty)
        empty.tap()
        try press("romaji")
        try enter("syouennha", as: "しょうえんは")
        choose("荘園は")
        photo("keyboard-memo")
        let memo = field(holding: "荘園は")
        waitFor(memo)
        let top = try XCTUnwrap(try keyPlaces()["1"]).minY
        XCTAssertLessThan(memo.frame.minY + 30, top)
        try press("enter", "1")
        waitFor(field(holding: "荘園は\n1"))
        try press("hide")
    }
}
