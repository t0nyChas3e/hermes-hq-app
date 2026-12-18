import XCTest

/// [tasks-projects] Mac Catalyst journeys of the project page (run with HQN_DESTINATION='platform=macOS,variant=Mac Catalyst'):
/// the hover bar, the right-click menu, ↑ ↓ / Return / Space. Needs the same seed as the iPhone journeys.
extension SessionsTests {
    private var macEnv: [String: String] { ProcessInfo.processInfo.environment }

    @MainActor private func macSite() throws -> XCUIApplication {
        try XCTSkipUnless(macEnv["HQN_SESSIONS_TASKS"] == "1" || macEnv["TEST_RUNNER_HQN_SESSIONS_TASKS"] == "1")
        let app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        XCTAssertTrue(app.cells["sessions.projectPage"].waitForExistence(timeout: 15), "the project page")
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10), "the Tasks block")
        return app
    }

    @MainActor func test42a_MacHoverBar() throws {
        let app = try macSite()
        let row = app.cells["task-row-Update the footer links"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        shot(app, "mac-0-page")
        row.hover()
        let done = app.buttons["task-row.hover.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4), "hover bar: Mark Done")
        XCTAssertTrue(app.buttons["task-row.hover.work"].exists, "hover bar: Work on It")
        XCTAssertTrue(app.buttons["task-row.hover.snooze"].exists, "hover bar: Snooze")
        XCTAssertTrue(app.buttons["task-row.hover.more"].exists, "hover bar: More")
        shot(app, "mac-1-hover-bar")
        done.click()
        XCTAssertTrue(waitUntil(8) { !row.exists }, "✓ ticks it off")
        shot(app, "mac-2-hover-done")
        let undo = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Undo'")).firstMatch
        if undo.waitForExistence(timeout: 5) { undo.click() }
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Undo brings it back")
    }

    @MainActor func test42b_MacRightClick() throws {
        let app = try macSite()
        let row = app.cells["task-row-Update the footer links"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.rightClick()
        let work = app.menuItems["Work on It"]
        XCTAssertTrue(work.waitForExistence(timeout: 4), "menu: Work on It")
        XCTAssertTrue(app.menuItems["Mark Done"].exists, "menu: Mark Done")
        XCTAssertTrue(app.menuItems["Open Task"].exists, "menu: Open Task")
        XCTAssertTrue(app.menuItems["Snooze"].exists || app.menuItems["Delete Task"].exists, "menu: Snooze / Delete")
        shot(app, "mac-3-right-click")
        app.menuItems["Delete Task"].click()
        let sheet = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Delete “'")).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 4), "Delete asks first")
        shot(app, "mac-4-delete-asks")
        app.buttons["Cancel"].firstMatch.click()
        XCTAssertTrue(row.exists, "Cancel keeps it")
    }

    @MainActor func test42c_MacKeys() throws {
        let app = try macSite()
        let row = app.cells["task-row-Update the footer links"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.click()   // focus / select the row
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "mac-5-selected")
        app.typeKey(.downArrow, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.5)
        shot(app, "mac-6-down")
        app.typeKey(.upArrow, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.5)
        shot(app, "mac-7-up")
        app.typeKey(" ", modifierFlags: [])
        let gone = waitUntil(8) { !row.exists }
        shot(app, "mac-8-space")
        XCTAssertTrue(gone, "Space ticks off the focused task")
    }
}
