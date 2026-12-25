import XCTest

/// アプリのキーボードを使った後に開き直し、すぐにタブを切り替えても固まらないことを確かめる
final class TabScreens: ScreenTest {
    func testSwitching() throws {
        for page in ["議事録", "宿題", "設定"] {
            open(page)
            waitFor(app.navigationBars[page])

            open("宿題")
            app.buttons["足す"].tap()
            waitFor(field("内容"))
            field("内容").tap()
            try press("romaji")
            try enter("aiueo", as: "あいうえお")
            try press("hide")
            app.terminate()
            launch()
        }
    }
}
