import Foundation
import Testing
@testable import HermesHQNative

// [tasks-projects] Owner 2026-12-13: "per project, not a global sheet". The one question a project's page asks, the order the
// project pickers list projects in, and a renamed project's link (HermesKit/Model/ProjectTaskLinkRules.swift).
@Suite(.serialized) struct ProjectTaskLinkTests {
    private let demo = "/Users/me/Projects/demo"
    private let other = "/Users/me/Projects/other"

    private func list(_ id: String, _ name: String, key: String? = nil) -> TodoUserSection {
        TodoUserSection(id: id, name: name, project: key.map { TodoProjectLink(key: $0, label: name) })
    }

    private func project(_ key: String, _ label: String) -> SessionProjectEntry { SessionProjectEntry(key: key, label: label) }

    private func task(_ id: String, in list: String, done: Bool = false) -> TodoTask {
        TodoTask(id: id, title: id, status: done ? "done" : "open", section: list, position: 0)
    }

    // MARK: L1 · the prompt

    @Test func theProjectsPageOffersItsSameNameList() throws {
        let lists = [list("a", "Chores"), list("b", " demo ")]
        let prompt = try #require(ProjectTasks.prompt(forProject: demo, lists: lists, projects: [project(demo, "Demo")],
                                                      tasks: [task("t1", in: "b"), task("t2", in: "b", done: true)], dismissed: []))
        #expect(prompt.list.id == "b" && prompt.openCount == 1 && prompt.others == 0)
    }

    @Test func noPromptWhenNothingMatchesOrTheProjectHasAListOrNotNowWasSaid() {
        let projects = [project(demo, "Demo")]
        #expect(ProjectTasks.prompt(forProject: demo, lists: [list("a", "Chores")], projects: projects, tasks: [], dismissed: []) == nil)
        #expect(ProjectTasks.prompt(forProject: demo, lists: [list("a", "Chores"), list("b", "Demo", key: demo)], projects: projects,
                                    tasks: [], dismissed: []) == nil)
        #expect(ProjectTasks.prompt(forProject: demo, lists: [list("b", "Demo")], projects: projects, tasks: [], dismissed: [demo + "/"]) == nil)
        // Not Now is for that project only: another project's page still asks.
        let both = [project(demo, "Demo"), project(other, "Other")]
        let lists = [list("b", "Demo"), list("c", "Other")]
        #expect(ProjectTasks.prompt(forProject: other, lists: lists, projects: both, tasks: [], dismissed: [demo]) != nil)
    }

    @Test func otherProjectsWithAWaitingListAreCountedForTheLinkOtherProjectsLine() throws {
        let both = [project(demo, "Demo"), project(other, "Other")]
        let lists = [list("b", "Demo"), list("c", "Other")]
        let prompt = try #require(ProjectTasks.prompt(forProject: demo, lists: lists, projects: both, tasks: [], dismissed: []))
        #expect(prompt.others == 1)
    }

    @Test func aProjectOnAnArchivedPageOrAnotherProjectsListIsNotOffered() {
        // The page's project is not among the projects a list can link to (archived): no question.
        #expect(ProjectTasks.prompt(forProject: demo, lists: [list("b", "Demo")], projects: [project(other, "Other")], tasks: [], dismissed: []) == nil)
        // A list already linked elsewhere is not "unlinked".
        #expect(ProjectTasks.prompt(forProject: demo, lists: [list("b", "Demo", key: other)], projects: [project(demo, "Demo")], tasks: [], dismissed: []) == nil)
    }

    // MARK: L3 · the pickers

    @Test func projectsWithNoListComeFirstAndArchivedOnesNeverAppear() {
        let entries = [project(demo, "Demo"), project(other, "Other"), project("/Users/me/Projects/old", "Old"),
                       project(SessionProjects.homeKey, "Home")]
        let lists = [list("a", "Notes", key: demo)]
        let picks = ProjectTasks.picks(entries: entries, lists: lists, archived: ["/Users/me/Projects/old"])
        #expect(picks.map(\.entry.label) == ["Other", "Demo"])
        #expect(picks.last?.holder?.id == "a" && picks.first?.holder == nil)
        // The list being edited does not count as the one holding its own project.
        let own = ProjectTasks.picks(entries: entries, lists: lists, archived: [], excludingList: "a")
        #expect(own.map(\.entry.label) == ["Demo", "Other", "Old"] && own.allSatisfy { $0.holder == nil })
    }

    // MARK: L6 · corners

    @Test func aRenamedProjectsLinkTakesItsNewName() {
        let lists = [list("a", "Notes", key: demo), list("b", "Same", key: other)]
        let fixes = ProjectTasks.relabelled(lists, among: [project(demo, "Demo App"), project(other, "Same")])
        #expect(fixes.map(\.id) == ["a"] && fixes.first?.link == TodoProjectLink(key: demo, label: "Demo App"))
    }

    @Test func unlinkingOrDeletingTheListLeavesTheProjectWithNoListAndNoCounts() {
        let lists = [list("a", "Demo", key: demo)]
        let tasks = [task("t1", in: "a")]
        #expect(ProjectTasks.list(forProject: demo, in: lists)?.id == "a")
        #expect(ProjectTasks.counts(ProjectTasks.openTasks(in: "a", of: tasks)) == .zero)
        let unlinked = ProjectTasks.linking("a", to: nil, in: lists)
        #expect(ProjectTasks.list(forProject: demo, in: unlinked) == nil)
        #expect(ProjectTasks.list(forProject: demo, in: []) == nil)   // deleted
        // A project that is gone leaves a dangling link: the list is its own again.
        #expect(ProjectTasks.project(of: lists[0], among: []) == nil)
    }

    @Test func aFolderlessProjectsKeyLinksLikeAnyOther() {
        let key = "id:otto/p1"
        let made = ProjectTasks.linking("a", to: TodoProjectLink(key: key, label: "Sketchbook"), in: [list("a", "Sketchbook")])
        #expect(ProjectTasks.list(forProject: key, in: made)?.id == "a")
    }
}
