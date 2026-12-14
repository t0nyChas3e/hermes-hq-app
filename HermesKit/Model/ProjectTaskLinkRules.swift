// [tasks-projects] Owner 2026-12-13: "per project, not a global sheet". The rules behind linking a task list to a project:
// the one inline question a project's page asks, the order the project pickers list projects in, and which lists a link
// follows when its project is renamed. No UIKit: unit-tested in Tests/Sessions/ProjectTaskLinkTests.

import Foundation

/// "Show your HQ list here?": an unlinked list that carries this project's name, offered on that project's page only.
nonisolated struct ProjectLinkPrompt: Hashable, Sendable {
    var list: TodoUserSection
    /// Open tasks in it: the prompt says what linking would show.
    var openCount: Int
    /// Other projects that also have a same-name list waiting: "Link Other Projects…" shows only when there are.
    var others: Int
}

/// A project as a picker lists it.
nonisolated struct ProjectPick: Hashable, Sendable, Identifiable {
    var entry: SessionProjectEntry
    /// The list that already holds it, if any: choosing the project moves the link.
    var holder: TodoUserSection?
    var id: String { entry.key }
}

nonisolated extension ProjectTasks {
    // MARK: The page's own question

    /// The prompt for the project on show: only when it has no list, an unlinked list carries its folded name, and Not Now
    /// has not been said for it. `projects` are the ones a list can link to (archived ones already left out).
    static func prompt(forProject key: String, paths: [String] = [], lists: [TodoUserSection], projects: [SessionProjectEntry],
                       tasks: [TodoTask], dismissed: Set<String>) -> ProjectLinkPrompt? {
        let here = normal(key)
        guard !here.isEmpty, !dismissed.map(normal).contains(here),
              list(forProject: key, paths: paths, in: lists) == nil else { return nil }
        let matches = nameMatches(lists: lists, projects: projects, tasks: tasks)
        guard let mine = matches.first(where: { normal($0.project.key) == here }) else { return nil }
        return ProjectLinkPrompt(list: mine.list, openCount: mine.openCount, others: matches.count - 1)
    }

    // MARK: Pickers

    /// The projects a picker offers, none archived: those with no list first (each group in the order given), then the ones
    /// a list already holds (choosing one of those moves its link).
    static func picks(entries: [SessionProjectEntry], lists: [TodoUserSection], archived: Set<String>,
                      excludingList listID: String? = nil) -> [ProjectPick] {
        let open = entries.filter { !$0.isFolder && $0.key != SessionProjects.homeKey && !archived.contains($0.key) }
        let picks = open.map { entry in ProjectPick(entry: entry, holder: holder(of: entry.key, besides: listID, in: lists)) }
        return picks.filter { $0.holder == nil } + picks.filter { $0.holder != nil }
    }

    // MARK: Renamed projects

    /// Lists whose link still carries a project's old name: the link's label is what bots see (`project_lists`), so it follows
    /// the project's own name. Each is `(list id, the link it should carry)`.
    static func relabelled(_ lists: [TodoUserSection], among entries: [SessionProjectEntry],
                           pathsByKey: [String: [String]] = [:]) -> [(id: String, link: TodoProjectLink)] {
        lists.compactMap { list in
            guard let link = list.project, let entry = project(of: list, among: entries, pathsByKey: pathsByKey),
                  !entry.label.isEmpty, entry.label != link.label else { return nil }
            return (list.id, TodoProjectLink(key: link.key, label: entry.label))
        }
    }
}
