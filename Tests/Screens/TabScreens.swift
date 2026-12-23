import XCTest

/// 開いてすぐにタブを切り替えても固まらないことを、何度も確かめる
final class TabScreens: ScreenTest {
    func testSwitching() {
        for turn in 0..<12 {
            if turn > 0 {
                app.terminate()
                launch()
            }
            let page = ["議事録", "宿題", "設定"][turn % 3]
            open(page)
            waitFor(app.navigationBars[page])
        }
    }
}
