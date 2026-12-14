import XCTest

/// [tasks-projects] Owner 2026-12-13: the project page's Tasks block has its own Filter and Sort, can be hidden, and its rows
/// swipe like chat rows. Run with HQN_SESSIONS_TASKS=1 (the fixture then serves a small tasks add-on, a list linked to Website).
extension SessionsTests {
    @MainActor func test40h_ProjectTasksFilterHideAndSwipes() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HQN_SESSIONS_TASKS"] == "1" || ProcessInfo.processInfo.environment["TEST_RUNNER_HQN_SESSIONS_TASKS"] == "1")
        let app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        XCTAssertTrue(app.cells["sessions.projectPage"].waitForExistence(timeout: 15))

        let head = app.cells["sessions.projectTasks.head"]
        XCTAssertTrue(head.waitForExistence(timeout: 10), "the Tasks heading")
        let first = app.cells["task-row-Pick fix A or B for the signup form"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertTrue(app.cells["sessions.projectTasks.foot"].exists, "All Tasks is always there")
        shot(app, "tasks-block")

        // Filter menu: the Tasks section.
        app.buttons["sessions.filter"].tap()
        XCTAssertTrue(app.buttons["sessions.filter.tasks.showing"].waitForExistence(timeout: 5))
        shot(app, "tasks-filter-menu")
        app.buttons["sessions.filter.tasks.showing"].tap()
        let hidden = app.buttons["Hidden"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        shot(app, "tasks-filter-show")
        hidden.tap()
        XCTAssertTrue(waitUntil(8) { !head.exists }, "Hidden removes the block")
        shot(app, "tasks-hidden")

        // The Filter menu brings it back.
        app.buttons["sessions.filter"].tap()
        let back = app.buttons["Show Tasks"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        shot(app, "tasks-filter-menu-hidden")
        back.tap()
        XCTAssertTrue(head.waitForExistence(timeout: 8))
        XCTAssertTrue(first.waitForExistence(timeout: 6))

        // All Open (nothing narrows it) shows the later task's heading count too.
        app.buttons["sessions.filter"].tap()
        app.buttons["sessions.filter.tasks.sort"].tap()
        XCTAssertTrue(app.buttons["Due Date"].waitForExistence(timeout: 5))
        shot(app, "tasks-filter-sort")
        app.buttons["Due Date"].tap()
        XCTAssertTrue(app.cells["task-row-Rewrite the pricing page"].waitForExistence(timeout: 6))

        // Swipes: part way, so the buttons show and nothing is done.
        let row = app.cells["task-row-Update the footer links"]
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4) && app.buttons["Delete"].exists && app.buttons["More"].exists)
        shot(app, "tasks-swipe-left")
        row.tap()   // closes the swipe
        Thread.sleep(forTimeInterval: 0.6)
        let rowAgain = app.cells["task-row-Update the footer links"]
        if rowAgain.exists {
            rowAgain.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: rowAgain.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
            XCTAssertTrue(app.buttons["Work on It"].waitForExistence(timeout: 4))
            shot(app, "tasks-swipe-right")
        }
    }
}
