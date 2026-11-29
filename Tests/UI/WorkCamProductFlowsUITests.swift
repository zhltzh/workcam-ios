// WORKCAM PRODUCT SOURCE - K06/K07/K08: the XCUITest source.
// Windows-owned product file. THE PRODUCT UI FLOWS, runnable by
// Mac via the WorkCamUITests target (the pbxproj's
// WorkCamUITests target + the WorkCam-Workflow scheme).
//
// XCODE_PENDING: the tests run in Xcode on the simulator/device;
// the flows, a11y identifiers and assertions are product source.
// Every identifier used here EXISTS in the product screens (the
// a11y-id discipline).

import XCTest

final class WorkCamProductFlowsUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: K06 - camera + project creation

    func testCreateProjectAndShootFlow() {
        let app = XCUIApplication()
        app.launch()

        // 1. the Shoot tab is the first screen (the field
        //    contract: open -> shoot in two taps max)
        XCTAssertTrue(app.buttons["camera_shutter_button"]
            .waitForExistence(timeout: 5))
        // no project selected -> the honest banner
        XCTAssertTrue(app.otherElements[
            "camera_destination_banner"].exists)

        // 2. Jobs -> create a project
        app.tabBars.buttons.element(boundBy: 1).tap()
        app.buttons["projects_create_button"].tap()
        app.textFields["project_create_name"].tap()
        app.textFields["project_create_name"]
            .typeText("Site Alpha")
        app.buttons["project_create_confirm"].tap()

        // 3. the project exists in the list
        XCTAssertTrue(app.buttons[
            "projects_row"].firstMatch.waitForExistence(
                timeout: 5))

        // 4. Shoot with the project active (select first)
        app.buttons["projects_row"].firstMatch.tap()
        app.buttons["photos_shoot_here_button"].tap()
        app.tabBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["camera_shutter_button"]
            .exists)
    }

    // MARK: K07 - photos, trust, report navigation

    func testTrustAndSetupNavigation() {
        let app = XCUIApplication()
        app.launch()

        // Setup -> Trust (the honest-vocabulary screen)
        app.tabBars.buttons.element(boundBy: 3).tap()
        XCTAssertTrue(app.buttons["setup_trust_entry"].exists)
        app.buttons["setup_trust_entry"].tap()
        // the attestation row says NOT_ATTESTED - the seven-claim
        // display never fabricates
        XCTAssertTrue(app.staticTexts
            .containing(NSPredicate(format:
                "label CONTAINS 'NOT_ATTESTED'"))
            .firstMatch.waitForExistence(timeout: 5))

        // Sync shows the pending count (0 or more, never fake)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["setup_sync_entry"].tap()
        XCTAssertTrue(app.staticTexts[
            "sync_pending_count"].waitForExistence(
                timeout: 5))
    }

    func testReportTabRejectsGenerationWithoutProject() {
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons.element(boundBy: 2).tap()
        // without a project the generate button is disabled - the
        // honest disabled state, never a dead tap
        let generate = app.buttons[
            "report_generate_button"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        XCTAssertFalse(generate.isEnabled)
    }

    // MARK: K08 - the capture failure path (no project)

    func testCaptureWithoutProjectShowsHonestMessage() {
        let app = XCUIApplication()
        app.launch()

        // no project: shutter still tappable (never a dead UI)
        app.buttons["camera_shutter_button"].tap()
        // the honest guidance appears
        XCTAssertTrue(app.staticTexts
            .containing(NSPredicate(format:
                "label CONTAINS 'project'"))
            .firstMatch.waitForExistence(timeout: 3))
    }
}
