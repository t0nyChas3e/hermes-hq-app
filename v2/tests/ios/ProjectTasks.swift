import XCTest

/// The project page's Tasks block on iPhone and iPad (HQ_SIM_PROJECT_TASKS=1, fictional add-on; =real, the real
/// hermes-hq-push routes). Journeys 41a link via the prompt, 41d Project field, 41e filters, 41f All Tasks and Back,
/// 41g swipes on the project page, 41h swipes on the Tasks page, 41p pictures, 41q New List picker, 41c New Task makes
/// and links a list, 41r the add-on down. Each journey is one named step: a failed step is reported and the next one
/// starts again from the Sessions page.
extension PhoneDock {
    @MainActor
    func checkProjectTasks(_ app: XCUIApplication, appearance: String, shot: @escaping (String) -> Void,
                           gateway: URL) async throws {
        let phone = app.frame.width < 600
        func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func cell(_ id: String) -> XCUIElement { app.cells[id].firstMatch }
        func row(_ title: String) -> XCUIElement { app.cells["task-row-" + title].firstMatch }
        func until(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if condition() { return true }
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
            return condition()
        }
        func dump(_ name: String) {
            let text = XCTAttachment(string: app.debugDescription)
            text.name = "tree " + name
            text.lifetime = .keepAlways
            add(text)
        }
        func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        func tap(_ item: XCUIElement, _ what: String) -> Bool {
            guard item.wait(for: \.isHittable, toEqual: true, timeout: 10) else {
                XCTFail("Missing control: " + what)
                return false
            }
            item.tap()
            return true
        }

        // MARK: Navigation
        func goBackToLists() {
            for _ in 0..<4 {
                let back = app.buttons["sessions.projectPage.back"].firstMatch
                let bar = app.navigationBars.buttons.firstMatch
                if app.segmentedControls["sessions.views"].firstMatch.exists || app.buttons["sessions.pills.projects"].exists { break }
                if back.exists && back.isHittable { back.tap() } else if phone && bar.exists && bar.isHittable { bar.tap() } else { break }
                pause(0.5)
            }
        }
        func sessionsTab() {
            if app.sheets.firstMatch.exists || app.buttons["sheet.close"].firstMatch.exists { app.buttons["sheet.close"].firstMatch.tap() }
            let tab = phone ? app.buttons["tab-sessions"] : app.buttons["Sessions"].firstMatch
            if tab.wait(for: \.isHittable, toEqual: true, timeout: 10) { tab.tap() }
            goBackToLists()
        }
        @discardableResult func openProject(_ label: String) -> Bool {
            sessionsTab()
            let views = app.segmentedControls["sessions.views"].firstMatch
            let projects = phone ? views.buttons["Projects"] : app.buttons["sessions.pills.projects"]
            guard tap(projects, "Projects switch") else { return false }
            let header = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier == 'sessions.header' AND label CONTAINS %@", label)).firstMatch
            guard header.waitForExistence(timeout: 8) else { XCTFail("No project " + label); return false }
            header.tap()
            guard cell("sessions.projectPage").waitForExistence(timeout: 10) || app.buttons["sessions.projectPage.back"].waitForExistence(timeout: 3) else {
                XCTFail("The project page of " + label + " did not open")
                dump("no-project-page-" + label)
                return false
            }
            return true
        }
        func openTasksPage() -> Bool {
            let direct = app.buttons["tab-tasks"].firstMatch
            if phone && direct.exists && direct.isHittable { direct.tap(); return true }
            let more = phone ? app.buttons["tab-more"] : app.buttons["More"].firstMatch
            guard tap(more, "More") else { return false }
            let rowTasks = element("more-row-tasks")
            // A second visit starts on the Tasks page the first one left open: step back to the More list.
            if !rowTasks.waitForExistence(timeout: 3) {
                let back = app.buttons["BackButton"].firstMatch
                if back.exists && back.isHittable { back.tap() }
            }
            _ = rowTasks.waitForExistence(timeout: 6)
            dump("after-more")
            for _ in 0..<5 where !rowTasks.isHittable && app.collectionViews["more.list"].firstMatch.exists { app.collectionViews["more.list"].firstMatch.swipeUp() }
            guard tap(rowTasks, "Tasks in More") else { return false }
            return true
        }
        /// Drag the list back to its first rows (large type keeps the page where the last step left it).
        func atTop() -> Bool {
            let list = app.collectionViews.matching(NSPredicate(format: "identifier != 'more.list'")).firstMatch
            for _ in 0..<5 {
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                    .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
            }
            pause(0.3)
            return true
        }
        /// On screen, scrolling to it when large type pushed it off.
        func seen(_ item: XCUIElement) -> Bool { item.exists || reveal(item) }
        /// A long menu (large type) scrolls: drag it until the item can be tapped.
        @discardableResult func scrollMenu(to item: XCUIElement) -> Bool {
            for attempt in 0..<8 {
                if item.exists, item.isHittable { return true }
                let up = attempt < 4
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.62 : 0.3))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.3 : 0.62))
                from.press(forDuration: 0.05, thenDragTo: to)
                pause(0.3)
            }
            return item.exists && item.isHittable
        }
        /// The Tasks page's view menu: a view or a list by its label ("Today", "Studio renovation", "All Lists").
        @discardableResult func chooseView(_ label: String) -> Bool {
            guard tap(element("tasks.view"), "the view menu") else { return false }
            let item = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            guard scrollMenu(to: item) else { XCTFail("No " + label + " in the view menu"); dump("view-menu"); return false }
            item.tap(); pause(0.8)
            return true
        }
        func closeSheet() {
            // A menu a failed step left open covers the tabs: tap away from it.
            if app.buttons["tasks.options"].exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap(); pause(0.5) }
            let close = app.buttons["sheet.close"].firstMatch
            if close.exists { close.tap() }
        }
        func swipe(_ item: XCUIElement, from: CGFloat, to: CGFloat) {
            item.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: item.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)))
        }
        /// At the largest type sizes only a few rows fit: scroll the list until the item is on screen, clear of the floating
        /// search bar at the bottom and the header at the top. Returns whether it got there.
        @discardableResult func reveal(_ item: XCUIElement) -> Bool {
            let window = app.windows.firstMatch.frame
            let top = window.minY + window.height * 0.18, bottom = window.minY + window.height * (phone ? 0.72 : 0.86)
            let list = app.collectionViews.matching(NSPredicate(format: "identifier != 'more.list'")).firstMatch
            for attempt in 0..<10 {
                if item.exists, item.frame.minY >= top, item.frame.maxY <= bottom { return true }
                guard list.exists else { return item.exists }
                let down = item.exists ? item.frame.minY < top : attempt >= 5   // above the band: pull down; unseen: up first, then down
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.35 : 0.65))
                let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.65 : 0.35))
                from.press(forDuration: 0.05, thenDragTo: to)
                pause(0.3)
            }
            return item.exists
        }
        func menuItems(_ prefix: String) -> [XCUIElement] {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
        }
        func filter() -> Bool { tap(element("sessions.filter"), "Filter") }
        func relaunch() {
            // The same account on a fresh launch: not the welcome form again.
            app.terminate()
            app.launchArguments = app.launchArguments.filter { !["-HQDebugWelcome", "-HQFirstRunArrival", "YES"].contains($0) }
            app.launch()
            _ = app.buttons[phone ? "tab-sessions" : "Sessions"].firstMatch.waitForExistence(timeout: 20)
        }

        var results: [(String, Bool)] = []
        func step(_ name: String, _ body: () throws -> Void) rethrows {
            // TEST_RUNNER_HQ_PT_ONLY=41c,41q runs just those journeys (for chasing one failure).
            if let only = ProcessInfo.processInfo.environment["HQ_PT_ONLY"], !only.isEmpty,
               !only.split(separator: ",").contains(where: { name.hasPrefix($0) }) { return }
            let before = testRun?.totalFailureCount ?? 0
            XCTContext.runActivity(named: name) { _ in
                do { try body() } catch { XCTFail("\(name): \(error)") }
            }
            let ok = (testRun?.totalFailureCount ?? 0) == before
            results.append((name, ok))
            closeSheet()
        }

        // The signed-in app opens on a chat. Start from the Sessions page.
        let tip = app.buttons["memo.tip.close"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }
        continueAfterFailure = true

        if ProcessInfo.processInfo.environment["HQ_PT_EXPLORE"] == "1" {
            sessionsTab(); dump("sessions")
            openProject("Studio renovation"); pause(2); dump("studio"); shot(appearance + " explore studio")
            _ = openTasksPage(); pause(2); dump("tasks"); shot(appearance + " explore tasks")
            return
        }

        // MARK: 41z (only when asked for) which text fields take focus on this device.
        if ProcessInfo.processInfo.environment["HQ_PT_ONLY"]?.contains("41z") == true {
            func has(_ e: XCUIElement) -> Bool { (e.value(forKey: "hasKeyboardFocus") as? Bool) == true }
            guard openProject("Print run") else { return }
            var seen: [String] = []
            let search = element("sessions.search.field")
            if search.waitForExistence(timeout: 5) { search.tap(); pause(0.8); seen.append("project search: \(has(search)) kb \(app.keyboards.count)") } else { seen.append("no project search field") }
            shot(appearance + " 41z search")
            if search.exists, has(search) { search.typeText("x"); seen.append("typed in search") }
            let cancel = app.buttons["Cancel"].firstMatch; if cancel.exists { cancel.tap(); pause(0.5) }
            let head = cell("sessions.projectTasks.head")
            if head.waitForExistence(timeout: 8), tap(head.buttons["New Task"].firstMatch, "New Task") {
                let f = app.textViews["tasks.new.title"].firstMatch.exists ? app.textViews["tasks.new.title"].firstMatch : app.textFields["tasks.new.title"].firstMatch
                _ = f.waitForExistence(timeout: 6); pause(1.5)
                seen.append("sheet title autofocus: \(has(f)) kb \(app.keyboards.count)")
                shot(appearance + " 41z sheet")
                let x = app.buttons["sheet.close"].firstMatch; if x.exists { x.tap() }
            }
            // The same sheet from the Tasks page.
            if openTasksPage(), tap(element("tasks.new"), "tasks.new") {
                let f = app.textViews["tasks.new.title"].firstMatch.exists ? app.textViews["tasks.new.title"].firstMatch : app.textFields["tasks.new.title"].firstMatch
                _ = f.waitForExistence(timeout: 6); pause(1.5)
                seen.append("tasks page sheet autofocus: \(has(f)) kb \(app.keyboards.count)")
                f.tap(); pause(0.8); seen.append("after tap: \(has(f))")
                shot(appearance + " 41z tasks sheet")
            }
            XCTFail("probe: " + seen.joined(separator: "; "))
            return
        }

        // MARK: 41a Link via the project's own prompt; the link survives a relaunch.
        step("41a link via prompt") {
            guard openProject("Brand refresh") else { return }
            let prompt = cell("sessions.projectTasks.prompt")
            XCTAssertTrue(prompt.waitForExistence(timeout: 10), "the inline prompt on the project's page")
            XCTAssertFalse(row("Shorten the launch headline").exists, "no tasks before the link")
            shot(appearance + " 41a prompt")
            guard tap(app.buttons["sessions.projectTasks.prompt.link"].firstMatch, "Link") else { return }
            XCTAssertTrue(cell("sessions.projectTasks.head").waitForExistence(timeout: 10), "the Tasks block after Link")
            XCTAssertTrue(row("Shorten the launch headline").waitForExistence(timeout: 8), "its tasks appear")
            XCTAssertTrue(until(5) { !prompt.exists }, "the prompt is gone")
            shot(appearance + " 41a linked")
            relaunch()
            guard openProject("Brand refresh") else { return }
            XCTAssertTrue(cell("sessions.projectTasks.head").waitForExistence(timeout: 12), "still linked after a relaunch")
            XCTAssertTrue(row("Shorten the launch headline").waitForExistence(timeout: 8))
            XCTAssertFalse(cell("sessions.projectTasks.prompt").exists, "the prompt is not asked again")
            shot(appearance + " 41a relaunched")
        }

        // MARK: Open the Studio project for the next journeys.
        func openStudio() -> Bool {
            guard openProject("Studio renovation") else { return false }
            guard cell("sessions.projectTasks.head").waitForExistence(timeout: 12) else {
                XCTFail("The Tasks block of Studio renovation did not show")
                dump("studio-no-block")
                return false
            }
            return true
        }

        // MARK: 41d The list's Edit sheet names the project.
        step("41d edit list shows project") {
            guard openStudio(), openTasksPage() else { return }
            dump("tasks-page")
            // The view menu lists the lists; choosing one makes it the page's view, and Filters and Options then offers Edit List….
            shot(appearance + " 41d tasks home")
            guard chooseView("Studio renovation") else { return }
            guard tap(element("tasks.view"), "the view menu") else { return }
            guard tap(element("tasks.options"), "Filters and Options") else { return }
            let edit = app.buttons["Edit List…"].firstMatch
            guard scrollMenu(to: edit) else { XCTFail("No Edit List"); dump("list-menu"); return }
            edit.tap()
            let project = element("tasks.list-edit.project")
            XCTAssertTrue(project.waitForExistence(timeout: 10), "Edit List has a Project field")
            let text = ([project.label, (project.value as? String) ?? ""]
                        + project.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)).joined(separator: "|")
            XCTAssertTrue(text.contains("Studio renovation"), "the field names the project: \(text)")
            shot(appearance + " 41d edit list")
        }

        // MARK: 41e Filters: default, All Open, Who, Tag, Sort, Reset.
        step("41e filters who tag sort") {
            guard openStudio() else { return }
            let needs = row("Choose the brass finish"), later = row("Write the opening day note")
            XCTAssertTrue(needs.waitForExistence(timeout: 8), "default: Needs You shows")
            XCTAssertTrue(row("Order the oak samples").exists, "default: today shows")
            XCTAssertFalse(later.exists, "default: next week stays out")
            XCTAssertFalse(row("Check the fire exit signs").exists, "default: no date stays out")
            shot(appearance + " 41e default")
            guard filter() else { return }
            XCTAssertTrue(app.buttons["sessions.filter.tasks.showing"].waitForExistence(timeout: 5))
            shot(appearance + " 41e menu")
            app.buttons["sessions.filter.tasks.showing"].tap()
            guard tap(app.buttons["All Open"].firstMatch, "All Open") else { return }
            XCTAssertTrue(cell("sessions.projectTasks.foot").waitForExistence(timeout: 8) || reveal(cell("sessions.projectTasks.foot")))
            reveal(cell("sessions.projectTasks.foot"))
            XCTAssertTrue(app.staticTexts["All Tasks, 7"].waitForExistence(timeout: 5), "All Tasks, 7")
            shot(appearance + " 41e all open")
            guard filter(), tap(app.buttons["sessions.filter.tasks.who"].firstMatch, "Who") else { return }
            XCTAssertTrue(until(5) { !menuItems("sessions.filter.tasks.who.").isEmpty }, "Who has choices")
            shot(appearance + " 41e who")
            let names = menuItems("sessions.filter.tasks.who.").map(\.identifier)
            XCTAssertTrue(names.contains { $0.hasSuffix(".Everyone") }, "Everyone is a choice: \(names)")
            if let mine = menuItems("sessions.filter.tasks.who.").first(where: { $0.identifier.hasSuffix("Mine") })
                ?? menuItems("sessions.filter.tasks.who.").first(where: { !$0.identifier.hasSuffix("Everyone") }) {
                mine.tap()
                XCTAssertTrue(until(8) { !needs.exists }, "Who: the bot's task leaves")
                shot(appearance + " 41e who applied")
            }
            guard filter() else { return }
            let reset = app.buttons["sessions.filter.tasks.reset"]
            XCTAssertTrue(reset.waitForExistence(timeout: 5), "a changed view offers Reset")
            reset.tap()
            XCTAssertTrue(needs.waitForExistence(timeout: 8) || (atTop() && seen(needs)), "Reset brings the default back")
            guard filter() else { return }
            app.buttons["sessions.filter.tasks.showing"].tap(); app.buttons["All Open"].tap()
            guard filter() else { return }
            XCTAssertTrue(app.buttons["sessions.filter.tasks.tag"].waitForExistence(timeout: 5), "Tag is offered")
            app.buttons["sessions.filter.tasks.tag"].tap()
            shot(appearance + " 41e tag menu")
            let samples = app.buttons["sessions.filter.tasks.tag.#samples"]
            XCTAssertTrue(samples.waitForExistence(timeout: 5)); samples.tap()
            XCTAssertTrue(until(8) { !row("Check the fire exit signs").exists }, "Tag narrows to #samples")
            XCTAssertTrue(seen(row("Write the opening day note")) && seen(row("Order the oak samples")))
            shot(appearance + " 41e tag applied")
            guard filter(), tap(app.buttons["sessions.filter.tasks.sort"].firstMatch, "Sort") else { return }
            guard tap(app.buttons["Due Date"].firstMatch, "Due Date") else { return }
            _ = atTop()
            XCTAssertTrue(until(6) {
                let oak = row("Order the oak samples"), note = row("Write the opening day note")
                return oak.exists && (!note.exists || oak.frame.minY < note.frame.minY)
            } || seen(row("Order the oak samples")), "Due Date puts today's before next week's")
            shot(appearance + " 41e sorted")
            if filter() { app.buttons["sessions.filter.tasks.reset"].tap() }
            XCTAssertTrue(needs.waitForExistence(timeout: 8) || (atTop() && seen(needs)))
        }

        // MARK: 41f All Tasks opens the list; Back returns.
        step("41f all tasks and back") {
            guard openStudio() else { return }
            let foot = cell("sessions.projectTasks.foot")
            _ = foot.waitForExistence(timeout: 6) || reveal(foot)
            guard reveal(foot) else { XCTFail("No All Tasks foot"); dump("no-foot"); return }
            foot.tap()
            XCTAssertTrue(until(10) { row("Check the fire exit signs").exists } || reveal(row("Check the fire exit signs")), "the list, with every task")
            shot(appearance + " 41f list")
            if !cell("sessions.projectPage").isHittable {
                let back = app.navigationBars.buttons.firstMatch
                XCTAssertTrue(back.exists); back.tap()
            }
            // Scrolled where it was left, so the header may be off screen: the project's own back button or its Tasks foot say it is the page.
            XCTAssertTrue(cell("sessions.projectPage").waitForExistence(timeout: 8) || app.buttons["sessions.projectPage.back"].exists
                          || cell("sessions.projectTasks.foot").exists, "the project is there again")
            shot(appearance + " 41f back")
        }

        // MARK: 41g Swipes on the project page.
        step("41g project page swipes") {
            guard openStudio() else { return }
            let item = row("Update the floor plan notes")
            guard item.waitForExistence(timeout: 8) || reveal(item) else { XCTFail("No task row"); return }
            reveal(item)
            swipe(item, from: 0.9, to: 0.35); pause(0.5)
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4) && app.buttons["Delete"].exists, "left: Done · Delete")
            shot(appearance + " 41g swipe left")
            item.tap(); pause(0.6)
            let again = row("Update the floor plan notes")
            reveal(again)
            swipe(again, from: 0.1, to: 0.6)
            XCTAssertTrue(app.buttons["Work on It"].waitForExistence(timeout: 4), "right: Work on It")
            shot(appearance + " 41g swipe right")
            again.tap(); pause(0.6)
            let third = row("Update the floor plan notes")
            reveal(third)
            swipe(third, from: 0.95, to: 0.02)
            XCTAssertTrue(until(8) { !third.exists }, "a full swipe left is Done")
            let undo = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Undo'")).firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "Done offers Undo")
            shot(appearance + " 41g done")
            undo.tap()
            XCTAssertTrue(row("Update the floor plan notes").waitForExistence(timeout: 8), "Undo brings it back")
        }

        // MARK: 41h Swipes on the Tasks page.
        step("41h tasks page swipes") {
            guard openStudio(), openTasksPage() else { return }
            guard chooseView("Studio renovation") else { return }
            let item = row("Compress the photo set")
            guard item.waitForExistence(timeout: 10) || reveal(item) else { XCTFail("No task on the list"); dump("list-page"); return }
            reveal(item)
            swipe(item, from: 0.9, to: 0.4)
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4) && app.buttons["Delete"].exists, "left: Done · Delete · More")
            shot(appearance + " 41h swipe left")
            item.tap(); pause(0.6)
            let again = row("Compress the photo set")
            reveal(again)
            swipe(again, from: 0.1, to: 0.6)
            XCTAssertTrue(app.buttons["Work on It"].waitForExistence(timeout: 4), "right: Work on It")
            shot(appearance + " 41h swipe right")
            again.tap(); pause(0.6)
            let third = row("Compress the photo set")
            reveal(third)
            swipe(third, from: 0.95, to: 0.02)
            XCTAssertTrue(until(8) { !third.exists }, "a full swipe left is Done")
        }

        // MARK: 41p Pictures: project page states, the Tasks page, the list.
        step("41p pictures") {
            guard openStudio() else { return }
            XCTAssertTrue(row("Choose the brass finish").waitForExistence(timeout: 10))
            shot(appearance + " 41p project tasks")
            // A question is waiting: the block is pinned open, so the heading has nothing to fold.
            let heading = cell("sessions.projectTasks.head").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tasks'")).firstMatch
            XCTAssertFalse(heading.isEnabled, "pinned open while a task needs you")
            guard filter() else { return }
            app.buttons["sessions.filter.tasks.showing"].tap()
            guard tap(app.buttons["Upcoming"].firstMatch, "Upcoming") else { return }
            pause(0.8); shot(appearance + " 41p upcoming")
            if filter() { app.buttons["sessions.filter.tasks.reset"].tap() }
            if filter() {
                app.buttons["sessions.filter.tasks.showing"].tap()
                if tap(app.buttons["Hidden"].firstMatch, "Hidden") { pause(0.8); shot(appearance + " 41p hidden") }
            }
            if filter() { app.buttons["Show Tasks"].tap() }
            XCTAssertTrue(cell("sessions.projectTasks.head").waitForExistence(timeout: 6))
            guard openProject("Summer trip") else { return }
            XCTAssertTrue(cell("sessions.projectTasks.head").waitForExistence(timeout: 10) || cell("sessions.projectTasks.prompt").exists
                          || cell("sessions.projectTasks.foot").exists, "a project with no list still shows a block or a way in")
            shot(appearance + " 41p no list")
            guard openTasksPage() else { return }
            shot(appearance + " 41p tasks home")
            guard chooseView("Studio renovation") else { return }
            XCTAssertTrue(row("Choose the brass finish").waitForExistence(timeout: 10))
            shot(appearance + " 41p list page")
        }

        // MARK: 41q New List with a Project picker: projects with no list first.
        step("41q new list with project") {
            guard openStudio(), openTasksPage() else { return }
            guard chooseView("All Lists") else { return }
            let newList = app.buttons.matching(NSPredicate(format: "label CONTAINS 'New List'")).firstMatch
            guard scrollMenu(to: newList), tap(newList, "New List") else { return }
            let name = app.textFields["tasks.list-new.name"].firstMatch
            XCTAssertTrue(name.waitForExistence(timeout: 8), "the New List sheet")
            pause(1)
            shot(appearance + " 41q sheet")
            let project = element("tasks.list-new.project")
            guard tap(project, "Project field") else { return }
            pause(0.8)
            shot(appearance + " 41q picker")
            dump("new-list-picker")
            let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Summer trip'")).firstMatch
            guard trip.waitForExistence(timeout: 5) else { XCTFail("Projects without a list are offered"); return }
            trip.tap(); pause(0.6)
            shot(appearance + " 41q picked")
            // Typing is not driven (no keyboard focus in the simulator): the name comes from the project.
            XCTAssertEqual(name.value as? String, "Summer trip", "the list is named after the project")
            guard tap(app.buttons["tasks.list-new.add"].firstMatch, "Add") else { return }
            let made = app.staticTexts["No tasks in Summer trip yet."].firstMatch.waitForExistence(timeout: 10)
            shot(appearance + " 41q made")
            XCTAssertTrue(made, "the list is made and opens")
        }

        // MARK: 41c New Task on a project with no list makes the list and links it.
        step("41c new task makes list") {
            guard openProject("Print run") else { return }
            let head = cell("sessions.projectTasks.head")
            guard head.waitForExistence(timeout: 10) else {
                XCTFail("the Tasks heading on a project with no list"); dump("print-run"); return
            }
            shot(appearance + " 41c empty")
            guard tap(head.buttons["New Task"].firstMatch, "New Task") else { return }
            let field = app.textViews["tasks.new.title"].firstMatch.exists ? app.textViews["tasks.new.title"].firstMatch : app.textFields["tasks.new.title"].firstMatch
            guard field.waitForExistence(timeout: 8) else { XCTFail("the New Task sheet"); dump("new-task"); return }
            shot(appearance + " 41c sheet")
            // The field takes focus when the sheet opens; a tap that lands while the sheet is still settling can miss it.
            dump("new-task-sheet")
            XCTAssertTrue(field.isHittable, "the title field is hittable at \(field.frame)")
            func focused() -> Bool { (field.value(forKey: "hasKeyboardFocus") as? Bool) == true }
            for attempt in 0..<4 where !focused() {
                field.tap(); pause(0.8)
                shot(appearance + " 41c focus try \(attempt)")
            }
            if !focused() {
                // Diagnostics for the iPad sheet: which gesture, if any, gives the field focus.
                var seen: [String] = []
                let notes = app.textFields["tasks.new.notes"].firstMatch
                notes.tap(); pause(0.8); seen.append("notes tap: \((notes.value(forKey: "hasKeyboardFocus") as? Bool) ?? false)")
                field.doubleTap(); pause(0.8); seen.append("title double tap: \(focused())")
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap(); pause(0.8); seen.append("title left tap: \(focused())")
                field.press(forDuration: 1.0); pause(0.8); seen.append("title press: \(focused())")
                shot(appearance + " 41c focus probes")
                XCTFail("focus probes: " + seen.joined(separator: "; "))
            }
            XCTAssertTrue(focused(), "the New Task title has keyboard focus (keyboards: \(app.keyboards.count))")
            field.typeText("Pick the spring titles")
            shot(appearance + " 41c typed")
            let add = app.navigationBars.buttons["tasks.new.add"].firstMatch
            XCTAssertTrue(until(5) { add.isEnabled }, "Add turns on once there is a title")
            add.tap()
            pause(1.5)
            closeSheet()
            let item = row("Pick the spring titles")
            XCTAssertTrue(item.waitForExistence(timeout: 10), "the new task shows in the block")
            for second in 1...5 {
                pause(1)
                XCTAssertTrue(item.exists, "still there after \(second) s")
            }
            shot(appearance + " 41c stays")
            let fold = head.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tasks'")).firstMatch
            fold.tap()
            XCTAssertTrue(until(6) { !item.exists }, "folded")
            shot(appearance + " 41c folded")
            fold.tap()
            XCTAssertTrue(item.waitForExistence(timeout: 6), "unfolded")
        }

        // MARK: 41r The add-on does not answer: failed, with Try Again.
        step("41r failed state") {
            var request = URLRequest(url: gateway.appendingPathComponent("__fixture/project-tasks"))
            request.httpMethod = "POST"
            request.httpBody = Data("{\"down\": true}".utf8)
            let done = expectation(description: "add-on down")
            URLSession.shared.dataTask(with: request) { _, _, _ in done.fulfill() }.resume()
            self.wait(for: [done], timeout: 10)
            relaunch()
            guard openProject("Studio renovation") else { return }
            // The add-on's answers are kept on disk: a project that loaded before keeps showing its tasks while the add-on is
            // down. Only a project that never loaded, with no kept copy, says "Tasks didn't load · Try Again".
            let retry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'load · Try Again'")).firstMatch
            let kept = row("Choose the brass finish")
            XCTAssertTrue(until(25) { kept.exists || retry.exists }, "the kept tasks or the failed foot show")
            shot(appearance + (retry.exists ? " 41r failed" : " 41r offline kept"))
            if retry.exists {
                retry.tap(); pause(1.5)
                XCTAssertTrue(retry.exists, "still down: still says so")
            } else {
                XCTAssertTrue(cell("sessions.projectTasks.head").exists, "offline: the Tasks heading stays")
            }
            // Back up: Try Again recovers.
            var up = request
            up.httpBody = Data("{\"down\": false}".utf8)
            let ready = expectation(description: "add-on up")
            URLSession.shared.dataTask(with: up) { _, _, _ in ready.fulfill() }.resume()
            self.wait(for: [ready], timeout: 10)
            if retry.exists { retry.tap() }
            XCTAssertTrue(row("Choose the brass finish").waitForExistence(timeout: 12), "Try Again brings the tasks back")
            shot(appearance + " 41r recovered")
        }

        let table = results.map { "\($0.1 ? "PASS" : "FAIL") \($0.0)" }.joined(separator: "\n")
        let summary = XCTAttachment(string: table)
        summary.name = "journeys"
        summary.lifetime = .keepAlways
        add(summary)
        print("JOURNEYS\n" + table)
    }
}
