import XCTest

/// Runs the app in the simulator, with a made-up band but with real alarms from iOS.
/// This can't show how a locked iPhone behaves. That's what the tests on the phone are for.
@MainActor
final class SleepAlarmUITests: XCTestCase {
    private var app: XCUIApplication { XCUIApplication() }
    private var homeScreen: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    /// The app replaces an alarm in the background, and the new one rings.
    func testQuickTest() {
        openApp()
        startTest("Quick test")
        XCUIDevice.shared.press(.home)

        let stop = homeScreen.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'stop'")).firstMatch
        let isRinging = stop.waitForExistence(timeout: 5 * 60)
        screenshot("Alarm ringing")
        note("Home Screen while ringing", homeScreen.debugDescription)
        XCTAssertTrue(isRinging, "The alarm never showed a Stop button")
        stop.tap()

        checkResult(["Heart rate recorded", "Alarm replaced in the background", "Alarm rang on time"])
    }

    /// Without an alarm, the app makes the noise itself.
    func testBackupSound() {
        openApp()
        startTest("Backup sound")
        XCUIDevice.shared.press(.home)
        sleep(200)
        screenshot("Backup sound in the background")

        app.activate()
        let stop = app.buttons["Stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 60), "The backup sound isn't playing")
        screenshot("Backup sound in the app")
        stop.tap()

        checkResult(["Backup sound started"])
    }

    override func tearDown() async throws {
        // Shows what was on screen when a test failed.
        screenshot("At the end")
    }

    // MARK: Steps

    private func openApp() {
        continueAfterFailure = false
        app.launch()
        // Alarms and notifications. A Mac on GitHub can take a while to show the first question.
        for _ in 0..<2 {
            let allow = homeScreen.buttons["Allow"]
            guard allow.waitForExistence(timeout: 60) else { break }
            screenshot("Question")
            allow.tap()
            // Otherwise this question can still be there when the loop looks for the next one.
            sleep(3)
        }
        XCTAssertTrue(app.staticTexts["Tests"].waitForExistence(timeout: 60))
        sleep(3)
        screenshot("Start screen")
    }

    private func startTest(_ name: String) {
        app.staticTexts[name].firstMatch.tap()
        sleep(2)
        screenshot(name)
        app.swipeUp()
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 60))
        screenshot("\(name), ready to start")
        XCTAssertTrue(start.isEnabled, "The test can't be started")
        start.tap()
        XCTAssertTrue(app.staticTexts["What happens"].waitForExistence(timeout: 60), "The test didn't start")
        sleep(2)
        screenshot("\(name), running")
    }

    private func checkResult(_ checks: [String]) {
        sleep(3)
        app.activate()
        XCTAssertTrue(app.staticTexts["Checks"].waitForExistence(timeout: 60), "There's no result")
        sleep(1)
        screenshot("Result")
        note("Result", app.debugDescription)
        app.swipeUp()
        screenshot("Result, further down")
        app.swipeDown()
        for check in checks {
            XCTAssertTrue(app.staticTexts[check].exists, "\(check) is missing")
        }
        XCTAssertTrue(app.staticTexts["Passed"].exists, "The test didn't pass")
    }

    // MARK: Evidence

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func note(_ name: String, _ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
