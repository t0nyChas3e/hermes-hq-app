import Foundation
import Testing
@testable import HermesHQNative

// [tasks-projects] Owner 2026-12-12: "one home per project". The Tasks block's rules (HermesKit/Model/ProjectTasks.swift).
@Suite struct ProjectTasksTests {
    private func task(_ id: String, status: String = "open", section: String? = "hq", position: Double = 0) -> TodoTask {
        TodoTask(id: id, title: id, status: status, section: section, position: position)
    }

    private func list(_ id: String, _ name: String, key: String? = nil) -> TodoUserSection {
        TodoUserSection(id: id, name: name, project: key.map { TodoProjectLink(key: $0, label: name) })
    }

    // MARK: Data shape

    @Test func sectionDecodesProject() throws {
        let json = #"{"id":"a","name":"Demo","project":{"key":"/Users/me/Projects/demo","label":"Demo"}}"#
        let section = try JSONDecoder().decode(TodoUserSection.self, from: Data(json.utf8))
        #expect(section.project == TodoProjectLink(key: "/Users/me/Projects/demo", label: "Demo"))
    }

    @Test func sectionWithoutOrWithBadProjectDecodesWithNone() throws {
        for json in [#"{"id":"a","name":"Demo"}"#, #"{"id":"a","name":"Demo","project":null}"#,
                     #"{"id":"a","name":"Demo","project":"x"}"#, #"{"id":"a","name":"Demo","project":{"key":""}}"#] {
            let section = try JSONDecoder().decode(TodoUserSection.self, from: Data(json.utf8))
            #expect(section.project == nil)
        }
    }

    @Test func encodeAlwaysSendsProject() throws {
        let linked = list("a", "Demo", key: "/Users/me/Projects/demo")
        let linkedJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(linked)) as! [String: Any]
        let project = linkedJSON["project"] as? [String: Any]
        #expect(project?["key"] as? String == "/Users/me/Projects/demo")
        // Unlinked: an explicit null, never a missing key.
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(list("b", "Other"))) as! [String: Any]
        #expect(plain.keys.contains("project"))
        #expect(plain["project"] is NSNull)
    }

    @Test func editedListKeepsItsProject() throws {
        var section = list("a", "Demo", key: "/Users/me/Projects/demo")
        section.name = "Demo 2"; section.color = "blue"
        let round = try JSONDecoder().decode(TodoUserSection.self, from: JSONEncoder().encode(section))
        #expect(round.project?.key == "/Users/me/Projects/demo")
    }

    @Test func answerReadsTheCapability() throws {
        let on = try JSONDecoder().decode(TodoListAnswer.self, from: Data(#"{"rev":1,"tasks":[],"lists":true,"project_links":true}"#.utf8))
        let off = try JSONDecoder().decode(TodoListAnswer.self, from: Data(#"{"rev":1,"tasks":[],"lists":true}"#.utf8))
        #expect(on.projectLinks)
        #expect(!off.projectLinks)
    }

    // MARK: Link lookup

    @Test func lookupPrefersTheKey() {
        let sections = [list("a", "Repo", key: "/Users/me/Projects/demo/app"), list("b", "Demo", key: "/Users/me/Projects/demo")]
        let hit = ProjectTasks.list(forProject: "/Users/me/Projects/demo/", paths: ["/Users/me/Projects/demo/app"], in: sections)
        #expect(hit?.id == "b")
    }

    @Test func lookupFallsBackToAProjectPathHoldingTheKey() {
        let sections = [list("a", "Demo", key: "/Users/me/Projects/demo/app")]
        #expect(ProjectTasks.list(forProject: "/Users/me/Projects/demo", paths: ["/Users/me/Projects/demo"], in: sections)?.id == "a")
        #expect(ProjectTasks.list(forProject: "/Users/me/Projects/demo", paths: [], in: sections) == nil)
        #expect(ProjectTasks.list(forProject: "/Users/me/Projects/demo", paths: ["/Users/me/Projects/dem"], in: sections) == nil)
        #expect(ProjectTasks.list(forProject: "", paths: ["/"], in: sections) == nil)
    }

    @Test func danglingLinkFindsNoProject() {
        let entries = [SessionProjectEntry(key: "/Users/me/Projects/demo", label: "Demo")]
        #expect(ProjectTasks.project(of: list("a", "Demo", key: "/Users/me/Projects/demo/"), among: entries)?.label == "Demo")
        #expect(ProjectTasks.project(of: list("a", "Demo", key: "/Users/me/Old/demo"), among: entries) == nil)
        #expect(ProjectTasks.project(of: list("a", "Demo"), among: entries) == nil)
    }

    // MARK: Order and rows

    @Test func orderIsQuestionReadyWorkingThenListOrder() {
        let open = [task("o1", position: 1), task("w1", status: "working", position: 2), task("r1", status: "ready", position: 3),
                    task("q1", status: "needs_you", position: 4), task("o2", position: 5)]
        #expect(ProjectTasks.ordered(open).map(\.id) == ["q1", "r1", "w1", "o1", "o2"])
    }

    @Test func openTasksFollowTheListAndLeaveDoneOut() {
        let tasks = [task("b", position: 2), task("a", position: 1), task("d", status: "done", position: 0), task("x", section: "other")]
        #expect(ProjectTasks.openTasks(in: "hq", of: tasks).map(\.id) == ["a", "b"])
    }

    @Test func threeRowsNormally() {
        let open = (1...7).map { task("t\($0)", position: Double($0)) }
        #expect(ProjectTasks.rows(open).map(\.id) == ["t1", "t2", "t3"])
    }

    @Test func needsYouAndFinishedAreNeverHidden() {
        let urgent = (1...4).map { task("q\($0)", status: $0 % 2 == 0 ? "ready" : "needs_you", position: Double($0)) }
        let rest = (1...3).map { task("o\($0)", position: Double(10 + $0)) }
        #expect(ProjectTasks.rows(urgent + rest).count == 4)
        let many = (1...8).map { task("q\($0)", status: "needs_you", position: Double($0)) }
        #expect(ProjectTasks.rows(many).count == ProjectTasks.hardCap)
    }

    @Test func aChipNarrowsToItsState() {
        let open = [task("o"), task("w", status: "working", position: 1), task("q", status: "needs_you", position: 2)]
        #expect(ProjectTasks.rows(open, chip: .working).map(\.id) == ["w"])
        #expect(ProjectTasks.rows(open, chip: .ready).isEmpty)
        #expect(ProjectTasks.emptyWords(chip: .question) == "No tasks need you")
        #expect(ProjectTasks.emptyWords(chip: nil) == "No open tasks")
    }

    @Test func headingCountsOpenTasks() {
        #expect(ProjectTasks.heading(open: 7) == "Tasks, 7")
        #expect(ProjectTasks.heading(open: 0) == "Tasks")
    }

    // MARK: Chips

    @Test func chipsCountTasksAndAddToChats() {
        let open = [task("q", status: "needs_you"), task("q2", status: "needs_you"), task("r", status: "ready"),
                    task("w", status: "working"), task("o")]
        let tasks = ProjectTasks.counts(open)
        #expect(tasks == ProjectChipCounts(needs: 2, ready: 1, busy: 1))
        let chats = ProjectChipCounts(needs: 1, ready: 3, busy: 0)
        #expect(ProjectTasks.sum(chats: chats, tasks: tasks) == ProjectChipCounts(needs: 3, ready: 4, busy: 1))
    }

    @Test func pillStatesFollowTheCounts() {
        #expect(ProjectTasks.states(.zero).isEmpty)
        #expect(ProjectTasks.states(ProjectChipCounts(needs: 1, ready: 0, busy: 2)) == [.needsYou, .working])
    }

    @Test func linkedTileWearsTheProjectsLook() {
        #expect(ProjectTasks.listLook(of: ProjectLook()).icon == "folder")
        #expect(ProjectTasks.listLook(of: ProjectLook()).color == nil)
        let look = ProjectLook(symbol: "hammer", color: 8)
        #expect(ProjectTasks.listLook(of: look).icon == "hammer")
        #expect(ProjectTasks.listLook(of: look).color == .blue)
        #expect(ProjectTasks.listLook(of: ProjectLook(emoji: "🚀", color: 0)).icon == "folder")
        for index in 0..<SessionColors.count { #expect(ProjectTasks.listLook(of: ProjectLook(color: index)).color != nil) }
    }

    // MARK: Names

    @Test func foldedNamesIgnoreCaseAccentsAndEdgeSpaces() {
        #expect(ProjectTasks.folded(" Café ") == ProjectTasks.folded("cafe"))
        #expect(ProjectTasks.folded("Demo") != ProjectTasks.folded("Demo App"))
    }

    @Test func matchesAreExactAndOnePerListAndProject() {
        let projects = [SessionProjectEntry(key: "/Users/me/a", label: "Café"), SessionProjectEntry(key: "/Users/me/b", label: "Demo"),
                        SessionProjectEntry(key: "/Users/me/c", label: "Hermes HQ"), SessionProjectEntry(key: "/Users/me/d", label: "Taken")]
        let lists = [list("1", "cafe"), list("2", "DEMO"), list("3", "HQ"), list("4", "Demo"), list("5", "Taken"),
                     list("6", "Linked", key: "/Users/me/z")]
        let linkedTaken = list("7", "Other", key: "/Users/me/d")
        let found = ProjectTasks.nameMatches(lists: lists + [linkedTaken], projects: projects,
                                             tasks: [task("t", section: "2"), task("u", status: "done", section: "2")])
        #expect(found.map(\.list.id) == ["1", "2"])
        #expect(found.map(\.project.key) == ["/Users/me/a", "/Users/me/b"])
        #expect(found.last?.openCount == 1)
    }

    // MARK: Moving a link

    @Test func linkingClearsThePreviousHolder() {
        let sections = [list("a", "One", key: "/Users/me/demo"), list("b", "Two")]
        let moved = ProjectTasks.linking("b", to: TodoProjectLink(key: "/Users/me/demo", label: "Demo"), in: sections)
        #expect(moved[0].project == nil)
        #expect(moved[1].project?.key == "/Users/me/demo")
        #expect(ProjectTasks.holder(of: "/Users/me/demo/", besides: "b", in: sections)?.id == "a")
        #expect(ProjectTasks.holder(of: "/Users/me/demo", besides: "a", in: sections) == nil)
        #expect(ProjectTasks.linking("a", to: nil, in: sections)[0].project == nil)
    }
}
