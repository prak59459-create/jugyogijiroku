import Foundation
import XCTest

/// 開いてすぐにタブを切り替えても固まらないことを、何度も確かめる
final class TabScreens: ScreenTest {
    func testSwitching() {
        let end = Date(timeIntervalSinceNow: 20 * 60)
        var turn = 0
        while Date() < end {
            if turn > 0 {
                app.terminate()
                launch()
            }
            let page = ["議事録", "宿題", "設定"][turn % 3]
            open(page)
            waitFor(app.navigationBars[page])
            turn += 1
        }
        print("タブを切り替えた回数: \(turn)")
    }
}
