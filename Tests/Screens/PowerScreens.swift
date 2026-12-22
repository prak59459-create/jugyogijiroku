import XCTest

/// 録音中に触らずにいると画面が暗くなり、触ると戻る
final class PowerScreens: ScreenTest {
    func testDimming() throws {
        switchDimming(on: true)
        open("今日")
        let current = app.buttons.matching(identifier: "録音").element(boundBy: 2)
        waitFor(current)
        scroll(to: current)
        current.tap()
        if app.alerts["できませんでした"].waitForExistence(timeout: 15) {
            app.alerts.buttons.firstMatch.tap()
            switchDimming(on: false)
            throw XCTSkip("音声の入力がない")
        }
        waitFor(app.buttons["終える"])

        let cover = find("label CONTAINS %@", "触ると戻ります")
        waitFor(cover, 180)
        XCTAssert(cover.label.hasPrefix("録音中"), cover.label)
        photo("dimmed")
        cover.tap()
        XCTAssert(cover.waitForNonExistence(timeout: 20))
        // 戻すために触っただけでは、下のボタンは押されない
        waitFor(app.staticTexts["録音中"])
        photo("brightened")

        app.buttons["終える"].tap()
        waitFor(app.buttons["録音を終える"])
        app.buttons["録音を終える"].tap()
        XCTAssert(app.buttons["終える"].waitForNonExistence(timeout: 30))
        switchDimming(on: false)
    }

    private func switchDimming(on isOn: Bool) {
        open("設定")
        let row = app.switches["触らない時は画面を暗くする"]
        scroll(to: row)
        // 行の中の、つまみの部分を押す
        let knob = row.switches.firstMatch
        (knob.exists ? knob : row).tap()
        photo("power-settings")
        let predicate = NSPredicate(format: "value == %@", isOn ? "1" : "0")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: row)], timeout: 20), .completed)
    }
}
