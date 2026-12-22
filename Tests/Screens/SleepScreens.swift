import XCTest

/// 録音中に触らずにいると画面が暗くなり、触ると戻る。
/// 録音が増えるので、名前の順でほかの試験より後に動かす。
final class SleepScreens: ScreenTest {
    func testDimming() throws {
        switchDimming(on: true)
        open("今日")
        try startRecording()

        let cover = find("label CONTAINS %@", "触ると戻ります")
        waitFor(cover, 180)
        XCTAssert(cover.label.hasPrefix("録音中"), cover.label)
        photo("dimmed")
        cover.tap()
        XCTAssert(cover.waitForNonExistence(timeout: 20))
        // 戻すために触っただけでは、下のボタンは押されない
        waitFor(app.staticTexts["録音中"])
        photo("brightened")

        finishRecording()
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
