import XCTest

/// 新しい版のお知らせから、「ファイル」に置いた Minutes.swiftpm（CI で入れておく）を選んで、新しい版を入れる。
/// GitHub が混んでいて受け取れない時もあるので、入れ終わるか、受け取れなかったと出る所までを確かめる。
final class UpdateScreens: ScreenTest {
    /// 今日はもう見たことにする。見に行くと、GitHub にある本当の版と比べて、お知らせが消える。
    override var arguments: [String] {
        let today = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return ["-versionChecked", String(format: "%04d-%02d-%02d", today.year ?? 0, today.month ?? 0, today.day ?? 0)]
    }

    func testUpdating() {
        let start = app.buttons["新しい版を入れる"]
        scroll(to: start)
        photo("update-notice")
        start.tap()

        // ファイルを選ぶ画面は別のアプリが出すので、シミュレーターの言葉になる
        let place = find("label == %@ OR label == %@", "On My iPad", "このiPad内")
        let project = find("label BEGINSWITH %@", "Minutes")
        if !project.waitForExistence(timeout: 20), place.waitForExistence(timeout: 20) { place.tap() }
        waitFor(project)
        photo("update-files")
        project.tap()
        let open = app.buttons.matching(NSPredicate(format: "label == 'Open' OR label == '開く'")).firstMatch
        if open.waitForExistence(timeout: 15), open.isEnabled { open.tap() }

        waitFor(find("label == %@ OR label CONTAINS %@", "新しい版を入れました", "受け取れませんでした"), 120)
        photo("update-done")
    }
}
