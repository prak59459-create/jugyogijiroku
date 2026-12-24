import XCTest

/// 「勉強」のページ。カードは Tests/demo.py の 5 枚と、議事録から作る 3 枚。
/// 名前の順に動くので、カードに答えた後で、テストの計画と小テストをする。
final class StudyScreens: ScreenTest {
    private let count = 8
    private var question: XCUIElement { app.staticTexts["question"].firstMatch }

    /// 「勉強」の行を押して開く
    private func openRow(_ name: String, title: String, line: UInt = #line) {
        let row = find("label BEGINSWITH %@", name)
        scroll(to: row)
        row.tap()
        waitFor(app.navigationBars[title], line: line)
    }

    private func goBack(from title: String, to previous: String = "勉強", line: UInt = #line) {
        app.navigationBars[title].buttons.firstMatch.tap()
        waitFor(app.navigationBars[previous], line: line)
    }

    /// 答えたカードは「今日の復習」から外れていくが、始めた復習では、1 枚も飛ばさず、2 度も出さない
    func testCards() throws {
        open("勉強")
        // 議事録から作ったカードが加わるのを待つ
        waitFor(find("label BEGINSWITH %@ AND label CONTAINS %@", "今日の復習", "\(count)枚"))
        photo("study")
        openRow("今日の復習", title: "復習")
        var asked: [String] = []
        for number in 1...count {
            waitFor(app.staticTexts["\(number) / \(count)"])
            asked.append(question.label)
            app.buttons["答えを見る"].tap()
            waitFor(app.buttons["覚えた"])
            if number == 1 { photo("study-card") }
            app.buttons["覚えた"].tap()
        }
        waitFor(app.staticTexts["終わりました"])
        XCTAssertEqual(Set(asked).count, count, "同じカードが出た: \(asked)")
        goBack(from: "復習")
        waitFor(find("label BEGINSWITH %@ AND label CONTAINS %@", "今日の復習", "0枚"))
    }

    /// 科目を選ぶと、範囲の授業とカードが集まり、テストまでの計画ができる
    func testExam() throws {
        open("勉強")
        openRow("テスト対策と勉強の計画", title: "テスト対策")
        let subject = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '科目'")).firstMatch
        waitFor(subject)
        subject.tap()
        let science = app.buttons["理科"].firstMatch
        waitFor(science)
        science.tap()
        waitFor(find("label CONTAINS %@", "範囲の授業（1）"))
        photo("study-exam")
        scroll(to: app.buttons["テストまでの計画を作る"].firstMatch)
        app.buttons["テストまでの計画を作る"].firstMatch.tap()
        goBack(from: "テスト対策")
        scroll(to: find("label BEGINSWITH %@", "理科のテスト（"))
        photo("study-plan")
    }

    /// ほかのページも開く
    func testPages() throws {
        open("勉強")
        for (index, name) in ["英単語帳", "全部の授業に聞く", "テストに出る所", "授業新聞", "よく出た言葉", "続いた日数", "学期のふりかえり"].enumerated() {
            openRow(name, title: name)
            sleep(3)
            photo("study-page-\(index + 1)")
            goBack(from: name)
        }
    }

    /// 答えるとカードの記録が変わるが、問題は変わらない
    func testQuiz() throws {
        open("勉強")
        openRow("4択の小テスト", title: "4択の小テスト")
        app.buttons["10問の小テストを始める"].firstMatch.tap()
        for number in 1...count {
            waitFor(app.staticTexts["\(number) / \(count)"])
            let asked = question.label
            app.buttons["choice"].firstMatch.tap()
            waitFor(app.buttons["次へ"])
            XCTAssertEqual(question.label, asked)
            if number == 1 { photo("study-quiz") }
            app.buttons["次へ"].tap()
        }
        waitFor(find("label BEGINSWITH %@", "\(count)問中"))
        goBack(from: "小テスト", to: "4択の小テスト")
        goBack(from: "4択の小テスト")
        scroll(to: find("label CONTAINS %@", "苦手な科目"))
        photo("study-chart")
    }
}
