import XCTest

// 「1分」を1秒に縮めて、ボタン操作・自動の切り替え・閉じている間の通知を確かめる。
final class PomodoroUITests: XCTestCase {
    private let carousel = XCUIApplication(bundleIdentifier: "com.apple.Carousel")

    override func setUp() { continueAfterFailure = true }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["POMO_MINUTE": "1", "POMO_RESET": "1"]
        app.launch()
        return app
    }

    // 初回だけ出る通知の許可を押す
    private func allowIfAsked() {
        for host in [carousel, XCUIApplication(bundleIdentifier: "com.apple.NanoUniverse.AegirProxyApp")] {
            let b = host.buttons["許可"]
            if b.waitForExistence(timeout: 6) {
                shot("許可の画面")
                if !b.isHittable { host.swipeUp() }
                b.tap()
                return
            }
        }
    }

    func testFullCycle() {
        let app = launch()
        app.buttons["スタート"].tap()
        allowIfAsked()
        // 許可の画面が出ている間に進んだ分を捨てて、最初から数える
        app.buttons["リセット"].tap()
        app.buttons["スタート"].tap()
        XCTAssertTrue(app.staticTexts["休憩"].waitForExistence(timeout: 25), "ワークの後に休憩へ")
        XCTAssertTrue(app.staticTexts["2 / 6セット"].waitForExistence(timeout: 8), "休憩の後に2セット目へ")
        shot("2セット目")
        XCTAssertTrue(app.staticTexts["長い休憩"].waitForExistence(timeout: 130), "6セット目の後に長い休憩へ")
        shot("長い休憩")
        XCTAssertTrue(app.staticTexts["1 / 6セット"].waitForExistence(timeout: 25), "長い休憩の後に1セット目へ")
    }

    func testPauseAndSkip() {
        let app = launch()
        app.buttons["スタート"].tap()
        allowIfAsked()
        app.buttons["一時停止"].tap()
        XCTAssertTrue(app.buttons["再開"].waitForExistence(timeout: 3))
        app.buttons["スキップ"].tap()
        XCTAssertTrue(app.staticTexts["休憩"].waitForExistence(timeout: 3))
        app.buttons["リセット"].tap()
        XCTAssertTrue(app.buttons["スタート"].waitForExistence(timeout: 3))
    }

    func testNotificationWhileClosed() {
        let app = launch()
        app.buttons["スタート"].tap()
        allowIfAsked()
        app.buttons["リセット"].tap()
        app.buttons["スタート"].tap()
        XCUIDevice.shared.press(.home)
        let n = carousel.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'ワーク終了'")).firstMatch
        let ok = n.waitForExistence(timeout: 30)
        sleep(2)   // 出てくる途中の絵を撮らない
        shot("閉じている間の通知")
        XCTAssertTrue(ok, "閉じていてもワーク終了の通知が出る")
    }
}
