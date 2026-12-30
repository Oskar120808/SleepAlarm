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
        waitForAlarm()
        alarmStopButton.tap()

        checkResult(["Heart rate recorded", "Alarm replaced in the background", "Alarm rang on time"])
        XCTAssertTrue(app.staticTexts["Passed"].exists, "The test didn't pass")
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
        XCTAssertTrue(app.staticTexts["Passed"].exists, "The test didn't pass")
    }

    /// Starts a night and ends it again. Then it's the end of a made-up night: the app finds the sleep start in the
    /// recording, moves the alarm and lets it ring. Nobody stops it at first, so the backup sound joins in.
    func testNight() {
        openApp()
        app.buttons["Start night"].tap()
        let end = app.buttons["End the night"]
        XCTAssertTrue(end.waitForExistence(timeout: 60), "The night didn't start")
        sleep(2)
        screenshot("Night, just started")
        app.swipeUp()
        end.tap()
        app.buttons["End it and cancel the alarm"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Google Health"].firstMatch.waitForExistence(timeout: 60), "There's no result")
        sleep(2)
        screenshot("Night, ended right away")

        let app = XCUIApplication()
        app.launchArguments = ["-fakeNight"]
        app.launch()
        let explanation = NSPredicate(format: "label CONTAINS 'You fell asleep at'")
        let asleep = app.descendants(matching: .any).matching(explanation).firstMatch
        XCTAssertTrue(asleep.waitForExistence(timeout: 90), "The app didn't find the sleep start")
        sleep(3)
        screenshot("Night, asleep")
        note("Night, asleep", app.debugDescription)

        XCUIDevice.shared.press(.home)
        waitForAlarm()
        sleep(130)
        screenshot("Alarm ringing for 2 minutes")
        alarmStopButton.tap()

        sleep(3)
        app.activate()
        XCTAssertTrue(asleep.waitForExistence(timeout: 60), "The result doesn't show the sleep start")
        sleep(5)
        screenshot("Morning")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["SleepAlarm found the same time"].waitForExistence(timeout: 30))
        sleep(1)
        screenshot("Morning, compared")
        app.swipeUp()
        sleep(1)
        screenshot("Morning, chart")
        checkResult(["Heart rate recorded", "Alarm moved", "Alarm rang on time", "Backup sound joined in"])
        XCTAssertFalse(app.images["Failed"].exists, "Something failed")

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Start night"].waitForExistence(timeout: 30))
        sleep(2)
        screenshot("Start screen with nights")
        app.swipeUp()
        sleep(1)
        screenshot("Start screen, further down")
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
        XCTAssertTrue(app.buttons["Start night"].waitForExistence(timeout: 60))
        sleep(3)
        screenshot("Start screen")
    }

    private func startTest(_ name: String) {
        app.swipeUp()
        app.staticTexts["Tests"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 60))
        sleep(1)
        screenshot("Tests")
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

    private var alarmStopButton: XCUIElement {
        homeScreen.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'stop'")).firstMatch
    }

    private func waitForAlarm() {
        let isRinging = alarmStopButton.waitForExistence(timeout: 6 * 60)
        screenshot("Alarm ringing")
        note("Home Screen while ringing", homeScreen.debugDescription)
        XCTAssertTrue(isRinging, "The alarm never showed a Stop button")
    }

    private func checkResult(_ checks: [String]) {
        sleep(3)
        app.activate()
        XCTAssertTrue(app.staticTexts["Checks"].waitForExistence(timeout: 60), "There's no result")
        sleep(1)
        screenshot("Result")
        note("Result", app.debugDescription)
        for check in checks {
            XCTAssertTrue(app.staticTexts[check].exists, "\(check) is missing")
        }
        app.swipeUp()
        screenshot("Result, further down")
        app.swipeDown()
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
