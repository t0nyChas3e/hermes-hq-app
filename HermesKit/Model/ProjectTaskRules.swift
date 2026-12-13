// [tasks-projects] Owner 2026-12-12: "one home per project". The rules behind working tasks from a project's page: which
// list a ＋ files into (and when a list is made or offered), which bot "Work on It" gives a task to, which folder a task's
// chat starts in, what the Task Page says about it, and when a task's row shows a pull request. No UIKit: every rule is
// unit-tested (Tests/Sessions/ProjectTasksWorkTests).

import Foundation

/// What the Tasks block's ＋ does for a project (link by use: nothing is set up before the first task).
nonisolated enum ProjectTaskAdd: Equatable, Sendable {
    /// The project has its list: file the task there.
    case use(TodoUserSection)
    /// A list with the project's name exists and holds no project: "Use your HQ list?" [Use] [New List].
    case ask(TodoUserSection)
    /// No list: make one named after the project (its icon and colour) and link it.
    case make
}

/// The bot "Work on It" gives a task to.
nonisolated enum ProjectWorkBot: Equatable, Sendable {
    case bot(String)
    /// Nothing says which: the row asks.
    case ask
}

nonisolated extension ProjectTasks {
    // MARK: ＋ New Task

    /// The project's list, else a list of its name that no project holds yet (asked about), else a new list.
    static func addPlan(key: String, label: String, paths: [String] = [], in sections: [TodoUserSection]) -> ProjectTaskAdd {
        if let list = list(forProject: key, paths: paths, in: sections) { return .use(list) }
        let name = folded(label)
        if !name.isEmpty, let same = sections.first(where: { $0.project == nil && folded($0.name) == name }) { return .ask(same) }
        return .make
    }

    /// The list a first ＋ makes: the project's name, its icon and colour (the list's own next colour when the project has
    /// none). 60 characters at most, as a list's name is.
    static func newList(id: String, label: String, look: ProjectLook, in sections: [TodoUserSection]) -> TodoUserSection {
        let wearing = listLook(of: look)
        return TodoUserSection(id: id, name: String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)),
                               color: (wearing.color ?? TodoLists.nextColor(sections)).rawValue,
                               icon: look.symbol == nil ? nil : wearing.icon)
    }

    // MARK: Work on It

    /// The task's bot, else its list's, else the project's default, else ask. Each must still be one of `bots`.
    static func workBot(task: TodoTask, list: TodoUserSection?, projectBot: String?, bots: [String]) -> ProjectWorkBot {
        for pick in [task.helper, list?.bot, projectBot] {
            if let pick, !pick.isEmpty, pick != ProjectDefaultBot.ask, bots.contains(pick) { return .bot(pick) }
        }
        return .ask
    }

    /// Whether giving the task to `bot` changes anything: it has none, or another bot, or is only the owner's.
    static func needsAssign(_ task: TodoTask, to bot: String) -> Bool {
        task.helper != bot || task.whoKind == .me
    }

    // MARK: The folder

    /// The folder a task's chat starts in: the root of the project its list is linked to, when that project is still there
    /// and its root is a real folder. Nil for a task in no list, a list with no project, a dangling link, or a project with
    /// no folder (then the chat starts as every task chat did).
    static func chatFolder(for task: TodoTask, in sections: [TodoUserSection], among entries: [SessionProjectEntry],
                           pathsByKey: [String: [String]] = [:]) -> String? {
        guard let id = task.section, let section = sections.first(where: { $0.id == id }),
              let entry = project(of: section, among: entries, pathsByKey: pathsByKey) else { return nil }
        let root = normal(entry.key)
        return root.hasPrefix("/") || root.hasPrefix("~/") ? root : nil
    }

    /// A folder as the Task Page says it: "~/Projects/demo" for a home folder, as is otherwise.
    static func folderWords(_ path: String) -> String {
        let root = normal(path)
        for home in ["/Users/", "/home/"] where root.hasPrefix(home) {
            let rest = root.dropFirst(home.count)
            guard let slash = rest.firstIndex(of: "/") else { return "~" }
            return "~" + rest[slash...]
        }
        return root
    }

    /// The Task Page's who-row line: "works in ~/Projects/demo", only when the chat was started in that folder.
    static func worksInWords(startedIn folder: String?, hasChat: Bool) -> String? {
        guard hasChat, let folder, !normal(folder).isEmpty else { return nil }
        return "works in \(folderWords(folder))"
    }

    // MARK: The row's pull request

    /// The mark a task's row draws for its chat's pull request: none while checking, unknown or absent.
    static func prMark(_ status: SessionPRStatus?) -> SessionPRStatus.State? {
        guard let status, status.drawsMark, status.state != .unknown, status.state != .none else { return nil }
        return status.state
    }
}
