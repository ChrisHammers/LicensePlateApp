//
//  LicensePlateAppUITests.swift
//  LicensePlateAppUITests
//
//  Created by Christopher Hammers on 11/11/25.
//

import XCTest

final class LicensePlateAppUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchWithUITestFlag() throws {
        let app = XCUIApplication()
        app.launchArguments = UITestLaunchHelper.launchArguments(uitest: true, skipOnboarding: false)
        app.launchEnvironment = UITestLaunchHelper.launchEnvironment(analyticsDisabled: true)
        app.launch()
        XCTAssertTrue(app.exists, "App should launch")
    }

    @MainActor
    func testSkipOnboardingShowsHome() throws {
        let app = XCUIApplication()
        UITestLaunchHelper.launchApp(app, skipOnboarding: true)
        // "RoadTrip Royale" is also the splash title, so it cannot prove Home was reached; the
        // "Active Trips" section header exists only on Home (rendered in both its empty and
        // populated states).
        XCTAssertTrue(
            app.staticTexts["Active Trips"].waitForExistence(timeout: UITestLaunchHelper.startupTimeout),
            "Home should show after the splash when onboarding is skipped"
        )
    }

    @MainActor
    func testLegacyOnboardingShowsWelcome() throws {
        let app = XCUIApplication()
        UITestLaunchHelper.launchApp(app, legacyOnboarding: true)
        XCTAssertTrue(
            app.buttons["Get Started"].waitForExistence(timeout: UITestLaunchHelper.startupTimeout),
            "Legacy onboarding should open on the Welcome step after the splash"
        )
    }

    /// L52: at the largest accessibility text size the Welcome column scrolls and its
    /// Get Started button stays on screen, so the first onboarding screen can be passed.
    @MainActor
    func testLegacyOnboardingWelcomePassableAtLargestTextSize() throws {
        let app = XCUIApplication()
        // The `-key value` pair goes first (see `UITestLaunchHelper.launchArguments`) so the
        // argument parser cannot pair a bare `--flag` with it.
        app.launchArguments =
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            + UITestLaunchHelper.launchArguments(uitest: true, legacyOnboarding: true)
        app.launchEnvironment = UITestLaunchHelper.launchEnvironment(analyticsDisabled: true)
        app.launch()

        let getStarted = app.buttons["Get Started"]
        XCTAssertTrue(
            getStarted.waitForExistence(timeout: UITestLaunchHelper.startupTimeout),
            "Legacy onboarding should open on the Welcome step after the splash"
        )
        XCTAssertTrue(getStarted.isHittable, "Get Started must be on screen at the largest text size")
        getStarted.tap()
        XCTAssertTrue(
            app.buttons["Continue"].waitForExistence(timeout: 15),
            "Tapping Get Started should open the safety notice step"
        )
    }

    @MainActor
    func testQuickSoloStartScreenWhenForced() throws {
        let app = XCUIApplication()
        UITestLaunchHelper.launchApp(app, quickSoloFirstSession: true)
        XCTAssertTrue(
            app.buttons["Start Quick Solo Trip"].waitForExistence(timeout: UITestLaunchHelper.startupTimeout),
            "Quick-solo start screen should show after the splash when forced"
        )
    }
}
