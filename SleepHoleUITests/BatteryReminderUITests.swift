import XCTest

/// The battery reminder (13l): during the setup of a night the phone at 30 % or less and unplugged gets a calm note; a plugged
/// phone gets none; it is gone when the setup ends. `-fakeBattery` works in the simulator only.
final class BatteryReminderUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The app is not reinstalled between tests: a night left in the store would be resumed by the next test class
    /// (13l: `GuideLanguageUITests` then found a running night instead of Settings). Leave an empty store behind.
    override func tearDown() {
        let app = XCUIApplication()
        app.launchArguments = ["-clearNights", "-screenshot", "-mute"]
        app.launch()
        app.terminate()
    }

    private func launch(_ battery: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", "30", "-testNightMinutes", "40",
                                "-fakeBattery", battery, "-screenshot", "-mute", "-lang", "en"]
        app.launch()
        return app
    }

    private func note(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The battery is at'")).firstMatch
    }

    func testTheNoteShowsInTheSetupAndIsGoneAfterIt() {
        let app = launch("0.24")
        let n = note(app)
        XCTAssertTrue(n.waitForExistence(timeout: 30), "no battery note in the setup")
        XCTAssertTrue(n.label.contains("24%"), "label: \(n.label)")
        XCTAssertTrue(n.label.contains("Put the phone on the charger"), "label: \(n.label)")
        XCTAssertTrue(app.buttons["Cancel night"].isHittable, "'Cancel night' is not reachable")
        XCTAssertTrue(n.waitForNonExistence(timeout: 90), "the note stayed after the setup")
    }

    func testNoNoteWhenCharging() {
        let app = launch("0.24,charging")
        XCTAssertTrue(app.buttons["Cancel night"].waitForExistence(timeout: 30))
        XCTAssertFalse(note(app).exists, "a charging phone got the note")
    }

    /// 14d (B49): both notes at once (battery + a low volume) at the default text size – "Cancel night" must stay above the
    /// floating tab bar and reachable without scrolling. (Larger text and small phones may scroll.)
    func testBothNotesLeaveCancelNightAboveTheTabBar() {
        let app = XCUIApplication()
        app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", "60", "-testNightMinutes", "40",
                                "-fakeBattery", "0.24", "-fakeVolume", "0.12", "-screenshot", "-mute", "-lang", "en"]
        app.launch()
        XCTAssertTrue(note(app).waitForExistence(timeout: 30), "no battery note")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The sound is turned down'")).firstMatch.exists, "no volume note")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'You can confirm getting up'")).firstMatch.exists, "the confirm hint is gone")
        sleep(2)
        let cancel = app.buttons["Cancel night"]
        XCTAssertTrue(cancel.isHittable, "'Cancel night' is not reachable without scrolling")
        XCTAssertLessThanOrEqual(cancel.frame.maxY, app.tabBars.firstMatch.frame.minY, "'Cancel night' overlaps the tab bar")
    }

    /// 14h (D1): AFTER the setup, with the volume note and the pause button on screen, "Cancel night" is still reachable
    /// without scrolling and ends above the tab bar; "Night sounds" and the pause sit side by side.
    func testAfterTheSetupCancelNightStaysAboveTheTabBar() {
        let app = XCUIApplication()
        app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", "5", "-testNightMinutes", "40",
                                "-fakeVolume", "0.12", "-ambience", "silence", "-screenshot", "-mute", "-lang", "en"]
        app.launch()
        let pause = app.buttons["Pause · 0 🪙"]
        XCTAssertTrue(pause.waitForExistence(timeout: 40), "no pause button after the setup")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The sound is turned down'")).firstMatch.exists, "no volume note")
        sleep(2)
        // a sound left playing by another test changes the label ("Brown noise · all night")
        let sound = app.buttons.matching(NSPredicate(format: "label == 'Night sounds' OR label CONTAINS 'until' OR label CONTAINS 'all night'")).firstMatch
        XCTAssertTrue(sound.exists, "no sound button")
        XCTAssertEqual(sound.label, "Night sounds")
        XCTAssertEqual(sound.frame.midY, pause.frame.midY, accuracy: 4, "the two buttons are not in one row")
        let cancel = app.buttons["Cancel night"]
        XCTAssertTrue(cancel.isHittable, "'Cancel night' is not reachable without scrolling")
        XCTAssertLessThanOrEqual(cancel.frame.maxY, app.tabBars.firstMatch.frame.minY, "'Cancel night' overlaps the tab bar")
        NSLog("14H-SLACK en after-setup gap above tab bar: \(app.tabBars.firstMatch.frame.minY - cancel.frame.maxY)")
    }

    /// Screenshot aid for step 14h (skipped unless `TEST_RUNNER_SHOT_DIR` is set): saves PNGs of the night screen.
    func testShots14h() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"], !dir.isEmpty else { throw XCTSkip("no SHOT_DIR") }
        let tag = ProcessInfo.processInfo.environment["SHOT_TAG"] ?? "x"
        let only = ProcessInfo.processInfo.environment["SHOT_SET"] ?? "all"
        func shot(_ name: String, _ lang: String, grace: String, extra: [String] = [], wait: UInt32) {
            let app = XCUIApplication()
            app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", grace, "-testNightMinutes", "40",
                                    "-fakeVolume", "0.12", "-ambience", "silence", "-screenshot", "-mute", "-lang", lang] + extra
            app.launch()
            sleep(wait)
            if lang == "en" {
                let cancel = app.buttons["Cancel night"]
                NSLog("14H-SLACK \(tag)-\(name) cancel hittable=\(cancel.isHittable) gap above tab bar=\(app.tabBars.firstMatch.frame.minY - cancel.frame.maxY)")
            }
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(tag)-\(name).png"))
            app.terminate()
        }
        if only == "all" || only == "main" {
            for l in ["en", "sk", "cs"] { shot("16pro-\(l)", l, grace: "5", wait: 12) }
            shot("setup-both-sk", "sk", grace: "90", extra: ["-fakeBattery", "0.24"], wait: 4)
        }
        if only == "all" || only == "small" { shot("17e-sk", "sk", grace: "5", wait: 12) }
        if only == "all" || only == "big" {
            shot("axxxl-sk", "sk", grace: "5",
                 extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-scrollToBottom"], wait: 12)
        }
    }

    /// 14i: while a sound plays the sound button shows only its name, so it and the pause share one row (sk / cs / en).
    func testWhileASoundPlaysTheSoundAndPauseShareOneRow() {
        let cancelLabels = ["en": "Cancel night", "sk": "Zrušiť noc", "cs": "Zrušit noc"]
        let pauseLabels = ["en": "Pause · 0 🪙", "sk": "Pauza · 0 🪙", "cs": "Pauza · 0 🪙"]
        let timeWords = ["en": "all night", "sk": "celú noc", "cs": "celou noc"]
        let names = ["en": "Brown noise", "sk": "Hnedý šum", "cs": "Hnědý šum"]
        for lang in ["sk", "cs", "en"] {
            let app = XCUIApplication()
            app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", "5", "-testNightMinutes", "40",
                                    "-fakeVolume", "0.12", "-ambience", "brown", "-screenshot", "-mute", "-lang", lang]
            app.launch()
            let pause = app.buttons[pauseLabels[lang]!]
            XCTAssertTrue(pause.waitForExistence(timeout: 40), "\(lang): no pause button")
            sleep(2)
            let sound = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", timeWords[lang]!)).firstMatch
            XCTAssertTrue(sound.exists, "\(lang): no sound button with the time words in its accessibility label")
            XCTAssertTrue(sound.label.contains(names[lang]!), "\(lang): \(sound.label)")
            XCTAssertTrue(sound.staticTexts[names[lang]!].exists, "\(lang): the visible label is not the short name")
            XCTAssertTrue(sound.isHittable && pause.isHittable, "\(lang): buttons not hittable")
            XCTAssertEqual(sound.frame.minY, pause.frame.minY, accuracy: 2, "\(lang): not one row")
            let cancel = app.buttons[cancelLabels[lang]!]
            XCTAssertTrue(cancel.isHittable, "\(lang): cancel not reachable")
            XCTAssertLessThanOrEqual(cancel.frame.maxY, app.tabBars.firstMatch.frame.minY, "\(lang): cancel overlaps the tab bar")
            app.terminate()
        }
    }

    /// Screenshot aid for step 14i (skipped unless `TEST_RUNNER_SHOT_DIR` is set): the night screen with a sound playing.
    func testShots14i() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"], !dir.isEmpty else { throw XCTSkip("no SHOT_DIR") }
        let tag = ProcessInfo.processInfo.environment["SHOT_TAG"] ?? "x"
        let only = ProcessInfo.processInfo.environment["SHOT_SET"] ?? "all"
        func shot(_ name: String, _ lang: String, extra: [String] = [], sheet: Bool = false) {
            let app = XCUIApplication()
            app.launchArguments += ["-clearNights", "-startTestNight", "-testNightGrace", "5", "-testNightMinutes", "40",
                                    "-fakeVolume", "0.12", "-ambience", "brown", "-screenshot", "-mute", "-lang", lang] + extra
            app.launch()
            sleep(12)
            if sheet { app.buttons.matching(NSPredicate(format: "label CONTAINS 'all night' OR label CONTAINS 'celú noc'")).firstMatch.tap(); sleep(2) }
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(tag)-\(name).png"))
            app.terminate()
        }
        if only == "all" || only == "main" {
            for l in ["en", "sk", "cs"] { shot("night-16pro-\(l)", l) }
            shot("sheet-16pro-sk", "sk", sheet: true)
        }
        if only == "all" || only == "small" { shot("night-17e-sk", "sk") }
        if only == "all" || only == "big" {
            shot("night-axxxl-sk", "sk", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-scrollToBottom"])
        }
    }
}
