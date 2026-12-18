import XCTest

/// [tasks-projects] Owner 2026-12-17: the Tasks ↔ Projects journeys, run end to end against the REAL hermes-hq-push
/// routes (scripts/e2e-tasks-projects.sh starts them as a local server and points the sessions fixture at them).
/// Each test needs the run's seed: HQN_SESSIONS_TASKS=1, HQN_TASKS_UPSTREAM=…, and for the link journey HQN_TASKS_LINKED=0.
extension SessionsTests {
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private func skipUnlessTasks(linked: Bool = true) throws {
        try XCTSkipUnless(env["HQN_SESSIONS_TASKS"] == "1" || env["TEST_RUNNER_HQN_SESSIONS_TASKS"] == "1")
        let seedLinked = (env["HQN_TASKS_LINKED"] ?? env["TEST_RUNNER_HQN_TASKS_LINKED"] ?? "1") != "0"
        try XCTSkipIf(seedLinked != linked)
    }

    @MainActor private func openSite(_ app: XCUIApplication) {
        XCTAssertTrue(app.cells["sessions.projectPage"].waitForExistence(timeout: 15), "the project page")
    }

    /// More › Tasks on an iPhone.
    @MainActor private func openTasksPage(_ app: XCUIApplication) {
        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 8)); more.tap()
        let tasks = app.cells["more-row-tasks"].exists ? app.cells["more-row-tasks"] : app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(tasks.waitForExistence(timeout: 8), "Tasks in More"); tasks.tap()
    }

    @MainActor private func dump(_ app: XCUIApplication, _ name: String) {
        if let dir = env["HQN_SHOTS_DIR"], !dir.isEmpty {
            try? app.debugDescription.write(toFile: dir + "/" + name + ".txt", atomically: true, encoding: .utf8)
        }
    }

    // MARK: 1. Link via the project's own prompt; Edit List shows the project; a relaunch keeps it.
    @MainActor func test41a_LinkViaPrompt() throws {
        try skipUnlessTasks(linked: false)
        var app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        openSite(app)
        let prompt = app.cells["sessions.projectTasks.prompt"]
        let appeared = prompt.waitForExistence(timeout: 10)
        shot(app, "link-0-page"); dump(app, "link-0-page")
        XCTAssertTrue(appeared, "the inline prompt on the project's own page")
        XCTAssertFalse(app.cells["task-row-Pick fix A or B for the signup form"].exists, "no tasks before the link")
        shot(app, "link-1-prompt")
        app.buttons["sessions.projectTasks.prompt.link"].tap()
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10), "the Tasks block after Link")
        XCTAssertTrue(app.cells["task-row-Pick fix A or B for the signup form"].waitForExistence(timeout: 6), "its tasks appear")
        XCTAssertFalse(prompt.exists, "the prompt is gone")
        shot(app, "link-2-linked")

        // Tasks page: the list's Edit sheet shows the project.
        openTasksPage(app)
        dump(app, "tasks-page-after-link")
        shot(app, "link-3-tasks-page")

        // A fresh launch keeps the link: the block at once, the prompt not asked again.
        app.terminate()
        app = launch(keepView: true, projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        openSite(app)
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.cells["task-row-Pick fix A or B for the signup form"].waitForExistence(timeout: 8), "still linked after a relaunch")
        XCTAssertFalse(app.cells["sessions.projectTasks.prompt"].exists)
        shot(app, "link-4-relaunched")
    }

    // MARK: 2. Relaunch keeps the link (no prompt again, block there at once).
    @MainActor func test41b_LinkSurvivesRelaunch() throws {
        try skipUnlessTasks(linked: true)
        let app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        openSite(app)
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.cells["sessions.projectTasks.prompt"].exists)
        shot(app, "relaunch-linked")
    }

    // MARK: 3. New Task on a project with no list makes + links the list; the task stays.
    @MainActor func test41c_NewTaskMakesList() throws {
        try skipUnlessTasks(linked: true)
        let app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/radio"])
        openSite(app)
        let head = app.cells["sessions.projectTasks.head"]
        XCTAssertTrue(head.waitForExistence(timeout: 10), "the Tasks heading on a project with no list")
        shot(app, "newtask-1-empty")
        dump(app, "newtask-1-empty")
        head.buttons["New Task"].tap()
        let field = app.textViews["tasks.new.title"].firstMatch.exists ? app.textViews["tasks.new.title"].firstMatch : app.textFields["tasks.new.title"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the New Task sheet")
        shot(app, "newtask-2-sheet")
        focus(field)
        field.typeText("Pick the spring titles")
        shot(app, "newtask-2a-typed")
        let add = app.navigationBars.buttons["tasks.new.add"].firstMatch
        XCTAssertTrue(waitUntil(5) { add.isEnabled }, "Add turns on once there is a title")
        add.tap()
        Thread.sleep(forTimeInterval: 1.5)   // the sheet stays open for the next task
        app.buttons["sheet.close"].firstMatch.tap()
        let row = app.cells["task-row-Pick the spring titles"]
        let showed = row.waitForExistence(timeout: 10)
        shot(app, "newtask-2b-after-add"); dump(app, "newtask-2b-after-add")
        XCTAssertTrue(showed, "the new task shows in the block")
        // It must stay (the old bug: it showed for a split second, then vanished).
        for second in 1...6 {
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(row.exists, "still there after \(second) s")
        }
        shot(app, "newtask-3-stays")
        // Nothing needs you here, so the heading folds and unfolds, and the fold is kept.
        let heading = head.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tasks'")).firstMatch
        heading.tap()
        XCTAssertTrue(waitUntil(6) { !row.exists }, "folded")
        shot(app, "newtask-4-folded")
        heading.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6), "unfolded")
    }

    @MainActor private func siteProject() -> XCUIApplication {
        let app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"])
        openSite(app)
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10), "the Tasks block")
        return app
    }

    @MainActor private func menuItems(_ app: XCUIApplication, prefix: String) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
    }

    // MARK: 4. Edit List shows the project; Open Project from the list.
    @MainActor func test41d_EditListShowsProject() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        openTasksPage(app)
        let pill = app.buttons["tasks.view.list.Website"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        shot(app, "list-0-home")
        pill.press(forDuration: 0.8)
        let edit = app.buttons["Edit List…"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let project = app.descendants(matching: .any)["tasks.list-edit.project"].firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 10), "Edit List has a Project field")
        shot(app, "list-2-edit"); dump(app, "list-2-edit")
        let text = ([project.label, (project.value as? String) ?? ""] + project.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)).joined(separator: "|")
        XCTAssertTrue(text.contains("Website"), "the field names the project: \(text)")
    }

    // MARK: 5. Filters: Today & Needs You by default, All Open, Who, Tag, Sort, Hidden, Reset.
    @MainActor func test41e_FiltersWhoTagSort() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        let needs = app.cells["task-row-Pick fix A or B for the signup form"], later = app.cells["task-row-Write the launch post"]
        XCTAssertTrue(needs.waitForExistence(timeout: 8), "default: Needs You shows")
        XCTAssertTrue(app.cells["task-row-Rewrite the pricing page"].exists, "default: today shows")
        XCTAssertFalse(later.exists, "default: a task for next week stays out")
        XCTAssertFalse(app.cells["task-row-Check the 404 page"].exists, "default: a task with no date stays out")
        shot(app, "filters-1-default")

        app.buttons["sessions.filter"].tap()
        XCTAssertTrue(app.buttons["sessions.filter.tasks.showing"].waitForExistence(timeout: 5))
        shot(app, "filters-2-menu"); dump(app, "filters-2-menu")
        app.buttons["sessions.filter.tasks.showing"].tap()
        XCTAssertTrue(app.buttons["All Open"].waitForExistence(timeout: 5)); app.buttons["All Open"].tap()
        XCTAssertTrue(app.cells["sessions.projectTasks.foot"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["All Tasks, 7"].waitForExistence(timeout: 5), "All Tasks, 7")
        shot(app, "filters-3-all-open")

        // Who.
        app.buttons["sessions.filter"].tap()
        XCTAssertTrue(app.buttons["sessions.filter.tasks.who"].waitForExistence(timeout: 5))
        app.buttons["sessions.filter.tasks.who"].tap()
        let whoItems = menuItems(app, prefix: "sessions.filter.tasks.who.")
        XCTAssertTrue(waitUntil(5) { !self.menuItems(app, prefix: "sessions.filter.tasks.who.").isEmpty }, "Who has choices")
        shot(app, "filters-4-who-menu")
        let names = whoItems.map(\.identifier)
        XCTAssertTrue(names.contains { $0.hasSuffix(".Everyone") }, "Everyone is a choice: \(names)")
        let mine = menuItems(app, prefix: "sessions.filter.tasks.who.").first { !$0.identifier.hasSuffix("Everyone") && ($0.identifier.contains("Me") || $0.identifier.contains("You")) }
            ?? menuItems(app, prefix: "sessions.filter.tasks.who.").first { !$0.identifier.hasSuffix("Everyone") }!
        mine.tap()
        XCTAssertTrue(waitUntil(8) { !needs.exists }, "Who: the bot's task leaves")
        shot(app, "filters-5-who-applied")

        // Reset, then Tag.
        app.buttons["sessions.filter"].tap()
        let reset = app.buttons["sessions.filter.tasks.reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5), "a changed view offers Reset"); reset.tap()
        XCTAssertTrue(needs.waitForExistence(timeout: 8))
        app.buttons["sessions.filter"].tap()
        app.buttons["sessions.filter.tasks.showing"].tap(); app.buttons["All Open"].tap()
        app.buttons["sessions.filter"].tap()
        XCTAssertTrue(app.buttons["sessions.filter.tasks.tag"].waitForExistence(timeout: 5), "Tag is offered (tasks carry #launch)")
        app.buttons["sessions.filter.tasks.tag"].tap()
        shot(app, "filters-6-tag-menu")
        let launch = app.buttons["sessions.filter.tasks.tag.#launch"]
        XCTAssertTrue(launch.waitForExistence(timeout: 5)); launch.tap()
        XCTAssertTrue(waitUntil(8) { !app.cells["task-row-Check the 404 page"].exists }, "Tag narrows to #launch")
        XCTAssertTrue(app.cells["task-row-Write the launch post"].exists && app.cells["task-row-Rewrite the pricing page"].exists)
        shot(app, "filters-7-tag-applied")

        // Sort: Due Date puts today's before next week's.
        app.buttons["sessions.filter"].tap()
        app.buttons["sessions.filter.tasks.sort"].tap()
        XCTAssertTrue(app.buttons["Due Date"].waitForExistence(timeout: 5)); shot(app, "filters-8-sort-menu"); app.buttons["Due Date"].tap()
        XCTAssertTrue(waitUntil(6) { app.cells["task-row-Rewrite the pricing page"].exists && app.cells["task-row-Rewrite the pricing page"].frame.minY < app.cells["task-row-Write the launch post"].frame.minY })
        shot(app, "filters-9-sorted")
        app.buttons["sessions.filter"].tap()
        app.buttons["sessions.filter.tasks.reset"].tap()
        XCTAssertTrue(needs.waitForExistence(timeout: 8))
    }

    // MARK: 6. All Tasks opens the project's list; Back returns.
    @MainActor func test41f_AllTasksOpensList() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        let foot = app.cells["sessions.projectTasks.foot"]
        XCTAssertTrue(foot.waitForExistence(timeout: 6))
        foot.tap()
        XCTAssertTrue(waitUntil(10) { app.cells["task-row-Check the 404 page"].exists }, "the list, with every task")
        shot(app, "alltasks-1-list"); dump(app, "alltasks-1-list")
        // iPhone: the list is pushed and Back returns. iPad / Mac: the list opens beside the project, which stays.
        if !app.cells["sessions.projectPage"].isHittable {
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.exists); back.tap()
        }
        XCTAssertTrue(app.cells["sessions.projectPage"].waitForExistence(timeout: 8), "the project is there again")
        shot(app, "alltasks-2-back")
    }

    // MARK: 7. Swipes on the project page: part way (buttons), then full left = Done (Undo), full right = Work on It.
    @MainActor func test41g_ProjectPageSwipes() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        let row = app.cells["task-row-Update the footer links"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        XCTAssertTrue(waitUntil(8) { !row.exists }, "a full swipe left is Done")
        shot(app, "swipe-project-1-done")
        let undo = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Undo'")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Done offers Undo")
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Undo brings it back")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)))
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "swipe-project-2-work-on-it"); dump(app, "swipe-project-2-work-on-it")
    }

    // MARK: 8. Swipes on the Tasks page.
    @MainActor func test41h_TasksPageSwipes() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        openTasksPage(app)
        let pill = app.buttons["tasks.view.list.Website"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10)); pill.tap()
        let row = app.cells["task-row-Compress the hero images"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)))
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4) && app.buttons["Delete"].exists && app.buttons["More"].exists, "left: Done · Delete · More")
        shot(app, "swipe-tasks-1-left")
        row.tap(); Thread.sleep(forTimeInterval: 0.6)
        let again = app.cells["task-row-Compress the hero images"]
        again.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1, thenDragTo: again.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        XCTAssertTrue(app.buttons["Work on It"].waitForExistence(timeout: 4), "right: Work on It")
        shot(app, "swipe-tasks-2-right")
        again.tap(); Thread.sleep(forTimeInterval: 0.6)
        // Full swipe left = Done.
        let third = app.cells["task-row-Compress the hero images"]
        third.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.1, thenDragTo: third.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        XCTAssertTrue(waitUntil(8) { !third.exists }, "a full swipe left is Done")
        shot(app, "swipe-tasks-3-done")
    }

    // MARK: Pictures for the polish pass (HQN_TASKS_TYPE=UICTContentSizeCategoryAccessibilityL for the large type run).
    private var typeArgs: [String] {
        guard let size = env["HQN_TASKS_TYPE"] ?? env["TEST_RUNNER_HQN_TASKS_TYPE"], !size.isEmpty else { return [] }
        return ["-UIPreferredContentSizeCategoryName", size]
    }

    @MainActor func test41p_Pictures() throws {
        try skipUnlessTasks(linked: true)
        var app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"] + typeArgs)
        openSite(app)
        XCTAssertTrue(app.cells["task-row-Pick fix A or B for the signup form"].waitForExistence(timeout: 10))
        shot(app, "p01-project-tasks"); dump(app, "p01-project-tasks")
        // The status menu narrows both blocks: Needs You.
        let status = app.buttons.matching(NSPredicate(format: "identifier == 'sessions.projectPage.place' OR label == 'Filter chats by status'")).firstMatch
        if status.waitForExistence(timeout: 3) {
            status.tap(); Thread.sleep(forTimeInterval: 0.6); shot(app, "p02a-status-menu"); dump(app, "p02a-status-menu")
            let needs = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Needs You'")).firstMatch
            if needs.waitForExistence(timeout: 3) {
                needs.tap(); Thread.sleep(forTimeInterval: 0.8); shot(app, "p02-needs-you-narrowed")
                status.tap(); Thread.sleep(forTimeInterval: 0.5)
                if app.buttons["sessions.projectPage.needs"].waitForExistence(timeout: 3) { app.buttons["sessions.projectPage.needs"].tap() }   // the same item again clears it
                Thread.sleep(forTimeInterval: 0.6); dump(app, "p02b-after-reset")
            }
        }
        // Folded.
        // A question is waiting: the block is pinned open, so the heading has nothing to fold.
        XCTAssertFalse(app.cells["sessions.projectTasks.head"].buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tasks'")).firstMatch.isEnabled, "pinned open while a task needs you")
        shot(app, "p03-pinned-open")
        // Narrowed to nothing: Tag #launch + Today.
        app.buttons["sessions.filter"].tap()
        app.buttons["sessions.filter.tasks.showing"].tap(); app.buttons["Upcoming"].tap()
        app.buttons["sessions.filter"].tap(); app.buttons["sessions.filter.tasks.who"].tap()
        menuItems(app, prefix: "sessions.filter.tasks.who.").first { $0.identifier.hasSuffix("Mine") }?.tap()
        Thread.sleep(forTimeInterval: 0.8); shot(app, "p04-upcoming-mine")
        app.buttons["sessions.filter"].tap(); app.buttons["sessions.filter.tasks.reset"].tap()
        // Hidden.
        app.buttons["sessions.filter"].tap(); app.buttons["sessions.filter.tasks.showing"].tap(); app.buttons["Hidden"].tap()
        Thread.sleep(forTimeInterval: 0.8); shot(app, "p05-hidden")
        app.buttons["sessions.filter"].tap(); app.buttons["Show Tasks"].tap()
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 6))
        // Partway swipes.
        let row = app.cells["task-row-Update the footer links"]
        if row.waitForExistence(timeout: 5) {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
            Thread.sleep(forTimeInterval: 0.5); shot(app, "p06-swipe-left"); row.tap(); Thread.sleep(forTimeInterval: 0.6)
            let again = app.cells["task-row-Update the footer links"]
            again.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1, thenDragTo: again.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
            Thread.sleep(forTimeInterval: 0.5); shot(app, "p07-swipe-right"); again.tap(); Thread.sleep(forTimeInterval: 0.6)
        }
        // A project that has no list.
        app.terminate()
        app = launch(projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/sales"] + typeArgs)
        openSite(app)
        XCTAssertTrue(app.cells["sessions.projectTasks.head"].waitForExistence(timeout: 10))
        shot(app, "p08-no-list")
        // Tasks page, list page, Edit List.
        openTasksPage(app)
        let pill = app.buttons["tasks.view.list.Website"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        shot(app, "p09-tasks-home")
        pill.press(forDuration: 0.8)
        if app.buttons["Edit List…"].firstMatch.waitForExistence(timeout: 5) {
            app.buttons["Edit List…"].firstMatch.tap()
            if app.descendants(matching: .any)["tasks.list-edit.project"].firstMatch.waitForExistence(timeout: 8) { shot(app, "p10-edit-list") }
            app.buttons["sheet.close"].firstMatch.tap()
        }
        pill.tap()
        XCTAssertTrue(app.cells["task-row-Pick fix A or B for the signup form"].waitForExistence(timeout: 10))
        shot(app, "p11-list-page"); dump(app, "p11-list-page")
    }

    // MARK: 9. New List (Tasks page) with a Project picker: projects with no list first.
    @MainActor func test41q_NewListWithProject() throws {
        try skipUnlessTasks(linked: true)
        let app = siteProject()
        openTasksPage(app)
        let newList = app.buttons.matching(NSPredicate(format: "label CONTAINS 'New List'")).firstMatch
        XCTAssertTrue(newList.waitForExistence(timeout: 10)); newList.tap()
        let name = app.textFields["tasks.list-new.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "the New List sheet")
        Thread.sleep(forTimeInterval: 1.5); shot(app, "newlist-0-opened")
        let project = app.descendants(matching: .any)["tasks.list-new.project"].firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 5), "a Project field")
        project.tap()
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "newlist-2-picker"); dump(app, "newlist-2-picker")
        let sales = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sales Playbook'")).firstMatch
        XCTAssertTrue(sales.waitForExistence(timeout: 5), "projects without a list are offered")
        sales.tap()
        Thread.sleep(forTimeInterval: 0.6); shot(app, "newlist-3-picked")
        // The name comes from the project. (Typing into the field is not driven here: this simulator run never brings the keys up for it.)
        XCTAssertEqual(name.value as? String, "Sales Playbook", "the list is named after the project")
        app.buttons["tasks.list-new.add"].firstMatch.tap()
        let made = app.staticTexts["No tasks in Sales Playbook yet."].firstMatch.waitForExistence(timeout: 10)   // the new list opens
        shot(app, "newlist-4-made"); dump(app, "newlist-4-made")
        XCTAssertTrue(made, "the list is made")
        shot(app, "newlist-4-made")
    }

    // MARK: 10. The add-on does not answer (run with HQN_TASKS_DEAD=1 after a linked run on this device): failed, with Try Again.
    @MainActor func test41r_FailedState() throws {
        try XCTSkipUnless(env["HQN_TASKS_DEAD"] == "1" || env["TEST_RUNNER_HQN_TASKS_DEAD"] == "1")
        let app = launch(keepView: true, projectPages: true, extra: ["-HQDebugSessionsGroupBy", "project", "-HQDebugSessionsProject", "/home/hermes/site"] + typeArgs)
        openSite(app)
        let foot = app.cells["sessions.projectTasks.foot"]
        let shown = foot.waitForExistence(timeout: 20)
        shot(app, "failed-1"); dump(app, "failed-1")
        XCTAssertTrue(shown, "the foot says it did not load")
        let retry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'load · Try Again'")).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "Try Again is a button")
        retry.tap(); Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(retry.exists, "still down: still says so")
    }
}
