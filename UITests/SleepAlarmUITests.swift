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
        waitForAlarm {
            startTest("Quick test")
        }
        alarmStopButton.tap()

        sleep(3)
        app.activate()
        XCTAssertTrue(app.staticTexts["Passed"].waitForExistence(timeout: 60), "The test didn't pass")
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

        XCTAssertTrue(app.staticTexts["Passed"].waitForExistence(timeout: 60), "The test didn't pass")
        checkResult(["Backup sound started"])
    }

    /// Starts a night and ends it again. Then it's the end of a made-up night: the app finds the sleep start in the
    /// recording, moves the alarm and lets it ring. Nobody stops it at first, so the backup sound joins in.
    func testNight() {
        openApp()
        chooseLatestTime()
        app.buttons["Start night"].tap()
        XCTAssertTrue(app.navigationBars["Good night"].waitForExistence(timeout: 60), "The night didn't start")
        sleep(2)
        screenshot("Night, just started")
        app.swipeUp()
        app.buttons["End the night"].tap()
        let confirm = app.buttons["End it and cancel the alarm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), "The app didn't ask whether to end the night")
        screenshot("Night, asking to end it")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Google Health"].firstMatch.waitForExistence(timeout: 60), "There's no result")
        sleep(2)
        screenshot("Night, ended right away")

        let laterThatNight = XCUIApplication()
        laterThatNight.launchArguments = ["-fakeNight"]
        let explanation = NSPredicate(format: "label CONTAINS 'You fell asleep at'")
        let asleep = app.descendants(matching: .any).matching(explanation).firstMatch
        waitForAlarm {
            laterThatNight.launch()
            XCTAssertTrue(asleep.waitForExistence(timeout: 90), "The app didn't find the sleep start")
            sleep(3)
            screenshot("Night, asleep")
            note("Night, asleep", app.debugDescription)
        }
        // The backup sound joins in after 2 minutes. Its notification covers the alarm's button for a few seconds.
        sleep(140)
        screenshot("Alarm ringing for 2 minutes")
        note("Home Screen after 2 minutes", homeScreen.debugDescription)
        if alarmStopButton.exists {
            alarmStopButton.tap()
        } else {
            app.activate()
            screenshot("Alarm ringing for 2 minutes, in the app")
            app.buttons["Stop"].tap()
        }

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
        sleep(2)
        checkResult(["Heart rate recorded", "Alarm moved", "Alarm rang on time", "Backup sound joined in"])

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

    /// The start screen is drawn again every second. That mustn't close the picker.
    private func chooseLatestTime() {
        // A problem here mustn't hide what the rest of the test would show.
        continueAfterFailure = true
        defer { continueAfterFailure = false }

        app.datePickers.firstMatch.tap()
        sleep(4)
        screenshot("Choosing the latest time")
        note("Choosing the latest time", app.debugDescription)
        XCTAssertTrue(app.pickerWheels.firstMatch.exists, "The time picker is gone")
        app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "6")
        // A tap next to the picker closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        sleep(2)
        screenshot("Start screen with another latest time")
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

    /// The alarm's own button. The app's notification has "stop" in its text too, but that doesn't prove that iOS shows
    /// the alarm.
    private var alarmStopButton: XCUIElement {
        homeScreen.buttons.matching(NSPredicate(format: "label ==[c] 'stop'")).firstMatch
    }

    /// Starts something that sets an alarm, and waits on the Home Screen until iOS shows that alarm.
    ///
    /// In the simulator, iOS sometimes tells the app that an alarm is ringing, but doesn't show it or play its sound.
    /// So far that was always the first alarm after the simulator had started. The app can't change that, so this tries
    /// again, but only if iOS did say that the alarm was ringing.
    private func waitForAlarm(after start: () -> Void) {
        for attempt in 1...3 {
            start()
            XCUIDevice.shared.press(.home)
            let isShown = alarmStopButton.waitForExistence(timeout: 6 * 60)
            screenshot(isShown ? "Alarm ringing" : "Alarm not shown")
            note("Home Screen while ringing", homeScreen.debugDescription)
            if isShown { return }

            app.activate()
            let isRinging = app.staticTexts["Nobody stopped the alarm for 2 minutes, so SleepAlarm is making noise too."]
            XCTAssertTrue(isRinging.waitForExistence(timeout: 60), "The alarm didn't ring")
            screenshot("Alarm not shown, in the app")
            print("Alarm \(attempt): iOS said that it was ringing, but didn't show it")
            app.buttons["Stop"].tap()
            let done = app.buttons["Done"]
            XCTAssertTrue(done.waitForExistence(timeout: 60), "There's no result")
            done.tap()
            sleep(3)
        }
        XCTFail("iOS didn't show any of 3 alarms")
    }

    private func checkResult(_ checks: [String]) {
        continueAfterFailure = true
        defer { continueAfterFailure = false }

        sleep(1)
        screenshot("Result")
        note("Result", app.debugDescription)
        for check in checks {
            // Rows that are far away from the screen don't exist yet.
            for _ in 0..<5 where !app.staticTexts[check].exists {
                app.swipeUp()
            }
            XCTAssertTrue(app.staticTexts[check].exists, "\(check) is missing")
        }
        XCTAssertFalse(app.images["Failed"].exists, "Something failed")
        app.swipeUp()
        sleep(1)
        screenshot("Result, further down")
        note("Result, further down", app.debugDescription)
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
