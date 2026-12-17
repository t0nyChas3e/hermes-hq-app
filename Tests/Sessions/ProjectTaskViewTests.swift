import Foundation
import Testing
@testable import HermesHQNative

// [tasks-projects] Owner 2026-12-13: "task-specific filters and sorting, remembered per project, synced". The pure rules
// (HermesKit/Model/ProjectTaskView.swift) and the stored choice.
@Suite struct ProjectTaskViewTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    /// Noon, 14 Dec 2026.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))! }

    private func task(_ id: String, status: String = "open", who: String = "me", due: String? = nil, starts: String? = nil,
                      priority: Int = 0, tags: [String] = [], position: Double = 0, created: String? = nil) -> TodoTask {
        var t = TodoTask(id: id, title: id, who: who, bot: who == "me" ? nil : "ivy", status: status, due: due, createdAt: created,
                         section: "demo", position: position)
        t.priority = priority; t.tags = tags; t.starts = starts
        return t
    }

    private func ids(_ tasks: [TodoTask]) -> [String] { tasks.map(\.id) }
    private func view(_ show: ProjectTaskShow, sort: ProjectTaskSort = .smart, who: TodoWho? = nil, tag: String? = nil) -> ProjectTaskView {
        ProjectTaskView(show: show, sort: sort, who: who, tag: tag)
    }

    // MARK: A task this page just made stays

    @Test func aJustMadeTaskStaysUnderTodayAndNeedsYou() {
        let open = [task("a", due: "2026-12-14"), task("fresh"), task("b", due: "2026-12-20")]
        let standard = ProjectTaskView.standard
        #expect(ids(ProjectTaskView.rows(open, view: standard, now: now, calendar: cal)) == ["a"], "an undated task is not today's")
        let kept = ProjectTaskView.rows(open, view: standard, now: now, calendar: cal, keeping: ["fresh"])
        #expect(Set(ids(kept)) == ["a", "fresh"], "what was just made stays, whatever the view")
        #expect(ids(ProjectTaskView.rows(open, view: standard, now: now, calendar: cal, keeping: ["gone"])) == ["a"], "a kept id that is not open adds nothing")
        // Full block: the kept task takes a row, it never pushes the others off the cap.
        let many = (1...5).map { task("t\($0)", due: "2026-12-14", position: Double($0)) } + [task("fresh")]
        let full = ProjectTaskView.rows(many, view: standard, now: now, calendar: cal, keeping: ["fresh"])
        #expect(full.count == 3 && full.contains { $0.id == "fresh" })
    }

    // MARK: Stored form

    @Test func theDefaultIsTodayAndNeedsYouAndStoresNothing() {
        #expect(ProjectTaskView.standard.show == .todayAndNeedsYou && ProjectTaskView.standard.sort == .smart)
        #expect(ProjectTaskView.standard.raw == "")
        #expect(ProjectTaskView(raw: nil) == .standard && ProjectTaskView(raw: "") == .standard)
    }

    @Test func aChoiceRoundTripsAndJunkReadsAsTheDefault() {
        let chosen = view(.upcoming, sort: .priority, who: .bot, tag: "home")
        #expect(ProjectTaskView(raw: chosen.raw) == chosen)
        #expect(ProjectTaskView(raw: "show=nope;sort=??;who=x;junk;=").show == .todayAndNeedsYou)
        #expect(ProjectTaskView(raw: "show=hidden").hidden)
        #expect(view(.allOpen).raw == "show=all")
    }

    // MARK: Show

    @Test func todayIsDueTodayOrBeforeOrStarted() {
        let overdue = task("overdue", due: "2026-12-10"), today = task("today", due: "2026-12-14"), later = task("later", due: "2026-12-20")
        let none = task("none"), started = task("started", starts: "2026-12-13"), notYet = task("notyet", due: "2026-12-14", starts: "2026-12-16")
        let open = [overdue, today, later, none, started, notYet]
        #expect(ids(ProjectTasks.filtered(open, view: view(.today), now: now, calendar: cal)) == ["overdue", "today", "started"])
        #expect(ids(ProjectTasks.filtered(open, view: view(.upcoming), now: now, calendar: cal)) == ["later", "notyet"])
        #expect(ids(ProjectTasks.filtered(open, view: view(.allOpen), now: now, calendar: cal)).count == 6)
    }

    @Test func needsYouIsAQuestionOrAFinishedPart() {
        let open = [task("q", status: "needs_you"), task("r", status: "ready"), task("w", status: "working"), task("o")]
        #expect(ids(ProjectTasks.filtered(open, view: view(.needsYou), now: now, calendar: cal)) == ["q", "r"])
    }

    @Test func theDefaultIsTodayPlusWhatNeedsYou() {
        let open = [task("today", due: "2026-12-14"), task("q", status: "needs_you", due: "2026-12-30"), task("later", due: "2026-12-30"),
                    task("w", status: "working")]
        #expect(ids(ProjectTasks.filtered(open, view: .standard, now: now, calendar: cal)) == ["today", "q"])
    }

    @Test func hiddenShowsNothingAndWhoAndTagNarrow() {
        let open = [task("a", who: "bot", tags: ["Home"]), task("b", who: "me", tags: ["work"]), task("c", who: "together")]
        #expect(ProjectTasks.filtered(open, view: view(.hidden), now: now, calendar: cal).isEmpty)
        #expect(ids(ProjectTasks.filtered(open, view: view(.allOpen, who: .bot), now: now, calendar: cal)) == ["a"])
        #expect(ids(ProjectTasks.filtered(open, view: view(.allOpen, tag: "home"), now: now, calendar: cal)) == ["a"])
        #expect(ProjectTasks.tags(in: open) == ["home", "work"])
    }

    // MARK: Sort

    @Test func everySortIsStableAndTiesFallToTheListsOrder() {
        let a = task("a", due: "2026-12-20", priority: 3, position: 3, created: "2026-12-01T10:00:00Z")
        let b = task("b", due: "2026-12-15", priority: 1, position: 2, created: "2026-12-03T10:00:00Z")
        let c = task("c", priority: 0, position: 1, created: "2026-12-02T10:00:00Z")
        let d = task("d", due: "2026-12-15", priority: 1, position: 4, created: "2026-12-04T10:00:00Z")
        let all = [a, b, c, d]
        #expect(ids(ProjectTasks.sorted(all, by: .listOrder, calendar: cal)) == ["c", "b", "a", "d"])
        #expect(ids(ProjectTasks.sorted(all, by: .due, calendar: cal)) == ["b", "d", "a", "c"])
        #expect(ids(ProjectTasks.sorted(all, by: .priority, calendar: cal)) == ["b", "d", "a", "c"])
        #expect(ids(ProjectTasks.sorted(all, by: .newest, calendar: cal)) == ["d", "b", "c", "a"])
        #expect(ids(ProjectTasks.sorted(all.reversed(), by: .due, calendar: cal)) == ["b", "d", "a", "c"])
    }

    @Test func smartPutsNeedsYouThenFinishedThenWorkingThenTheRest() {
        let open = [task("o", position: 1), task("w", status: "working", position: 2), task("r", status: "ready", position: 3),
                    task("q", status: "needs_you", position: 4)]
        #expect(ids(ProjectTasks.sorted(open, by: .smart, calendar: cal)) == ["q", "r", "w", "o"])
    }

    // MARK: Rows

    @Test func theBlockShowsThreeButNeverHidesWhatNeedsYou() {
        let plain = (1...6).map { task("p\($0)", due: "2026-12-14", position: Double($0)) }
        #expect(ProjectTasks.rows(plain, view: .standard, now: now, calendar: cal).count == 3)
        let urgent = (1...4).map { task("q\($0)", status: "needs_you", position: Double($0)) }
        #expect(ProjectTasks.rows(urgent + plain, view: .standard, now: now, calendar: cal).count == 4)
        let many = (1...9).map { task("m\($0)", status: "needs_you", position: Double($0)) }
        #expect(ProjectTasks.rows(many, view: .standard, now: now, calendar: cal).count == ProjectTasks.hardCap)
        #expect(ProjectTasks.rows(plain, view: view(.hidden), now: now, calendar: cal).isEmpty)
    }

    @Test func aChipListsItsStateWhateverShowSays() {
        let open = [task("w", status: "working"), task("o", due: "2026-12-14")]
        #expect(ProjectTasks.rows(open, view: .standard, now: now, calendar: cal).map(\.id) == ["o"])
        #expect(ProjectTasks.rows(open, view: .standard, chip: .working, now: now, calendar: cal).map(\.id) == ["w"])
    }

    @Test func theEmptyWordsSayWhatWasFiltered() {
        #expect(ProjectTasks.emptyWords(view: .standard, chip: nil) == "Nothing for today")
        #expect(ProjectTasks.emptyWords(view: view(.upcoming), chip: nil) == "Nothing upcoming")
        #expect(ProjectTasks.emptyWords(view: view(.needsYou), chip: nil) == "No tasks need you")
        #expect(ProjectTasks.emptyWords(view: view(.allOpen), chip: nil) == "No open tasks")
        #expect(ProjectTasks.emptyWords(view: view(.allOpen, who: .me), chip: nil) == "No tasks match")
        #expect(ProjectTasks.emptyWords(view: .standard, chip: .working) == "No tasks are working")
        #expect(ProjectTasks.allTasksWords(open: 7) == "All Tasks, 7")
    }

    // MARK: Kept per project, synced

    @Test func theChoiceIsKeptPerProjectAndSynced() {
        let dir = BotsTest.tempDirectory()
        func store() -> SessionStore {
            SessionStore(client: BotsFakeGatewayClient(), account: .botsTestAccount, cacheDirectory: dir, timing: .fast, autoStart: false)
        }
        let first = store()
        #expect(first.projectTaskView("/a") == .standard)
        first.setProjectTaskView("/a", view(.hidden))
        first.setProjectTaskView("/b", view(.allOpen, sort: .due))
        RosterDiskWriter.shared.flush()
        let again = store()
        #expect(again.projectTaskView("/a").hidden && again.projectTaskView("/b").sort == .due && again.projectTaskView("/c") == .standard)
        let synced = first.syncValue()
        #expect(synced["projectTaskViews"]?["/a"]?.string == "show=hidden")
        // Back to the defaults is carried (an empty string), not dropped.
        first.setProjectTaskView("/a", .standard)
        #expect(first.syncValue()["projectTaskViews"]?["/a"]?.string == "")
        first.adoptSynced(synced, merge: .replace, base: nil)
        #expect(first.projectTaskView("/a").hidden)
        first.adoptSynced(["sortBy": "updated"], merge: .replace, base: nil)
        #expect(first.projectTaskView("/a").hidden, "an old sync document erases nothing")
        let old = try? JSONDecoder().decode(SessionsDeviceState.self, from: Data("{}".utf8))
        #expect(old?.projectTaskViews.isEmpty == true)
    }
}
