import Foundation
import XCTest

/// アプリのキーボードを使った後に開き直し、すぐにタブを切り替えても固まらないことを、何度も確かめる
final class TabScreens: ScreenTest {
    func testSwitching() throws {
        let end = Date(timeIntervalSinceNow: 20 * 60)
        var turn = 0
        while Date() < end {
            let page = ["議事録", "宿題", "設定"][turn % 3]
            open(page)
            waitFor(app.navigationBars[page])

            open("宿題")
            app.buttons["足す"].tap()
            waitFor(field("内容"))
            field("内容").tap()
            try press("romaji")
            try enter("aiueo")
            try press("hide")
            app.terminate()
            launch()
            turn += 1
        }
        print("タブを切り替えた回数: \(turn)")
    }
}
