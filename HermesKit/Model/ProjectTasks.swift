// [tasks-projects] Owner 2026-12-12: "one home per project". The pure rules behind the project page's Tasks block: which
// list is a project's, which open tasks the block shows and in what order, what the header chips add up to, and which
// lists carry a project's name. No UIKit: every rule is unit-tested (Tests/Sessions/ProjectTasksTests).

import Foundation

/// What a task is in the three words the header chips use.
nonisolated enum ProjectTaskState: Int, Hashable, Sendable {
    /// `needs_you`: a bot has a question. Chip: Needs You.
    case question
    /// `ready`: a bot finished its part. Chip: New.
    case ready
    /// `working`: a bot is on it. Chip: Working.
    case working
    /// Anything else open.
    case open

    init(_ task: TodoTask) {
        switch task.status {
        case "needs_you": self = .question
        case "ready": self = .ready
        case "working": self = .working
        default: self = .open
        }
    }
}

/// The chat chips' counts, for tasks or for chats and tasks together.
nonisolated struct ProjectChipCounts: Hashable, Sendable {
    var needs = 0
    var ready = 0
    var busy = 0

    static let zero = ProjectChipCounts()

    static func + (a: ProjectChipCounts, b: ProjectChipCounts) -> ProjectChipCounts {
        ProjectChipCounts(needs: a.needs + b.needs, ready: a.ready + b.ready, busy: a.busy + b.busy)
    }
}

/// A list and a project that carry the same name, offered once by "Show these lists on their projects?".
nonisolated struct ProjectListMatch: Hashable, Sendable, Identifiable {
    var list: TodoUserSection
    var project: SessionProjectEntry
    /// Open tasks in the list: the sheet says what you would link.
    var openCount: Int
    var id: String { list.id }
}

nonisolated enum ProjectTasks {
    /// The most rows the block shows, and the most when tasks need you or are finished.
    static let shownRows = 3
    static let hardCap = 5

    // MARK: Which list

    /// The list that is `key`'s task list: the one linked to the key itself, else the one linked to a folder that one of
    /// the project's `paths` holds (a repo added later still finds it). Nil when none.
    static func list(forProject key: String, paths: [String] = [], in sections: [TodoUserSection]) -> TodoUserSection? {
        let key = normal(key)
        guard !key.isEmpty else { return nil }
        if let hit = sections.first(where: { $0.project.map { normal($0.key) } == key }) { return hit }
        let roots = paths.map(normal).filter { !$0.isEmpty }
        guard !roots.isEmpty else { return nil }
        return sections.first { section in
            guard let linked = section.project.map({ normal($0.key) }), !linked.isEmpty else { return false }
            return roots.contains { linked == $0 || linked.hasPrefix($0 + "/") }
        }
    }

    /// The project (an entry's key) a list is linked to, if the link still points at a project: its key, or a folder inside
    /// one of that project's paths. Nil is a dangling link ("folder not found").
    static func project(of section: TodoUserSection, among entries: [SessionProjectEntry],
                        pathsByKey: [String: [String]] = [:]) -> SessionProjectEntry? {
        guard let linked = section.project.map({ normal($0.key) }), !linked.isEmpty else { return nil }
        if let hit = entries.first(where: { normal($0.key) == linked }) { return hit }
        return entries.first { entry in
            (pathsByKey[entry.key] ?? []).map(normal).contains { linked == $0 || linked.hasPrefix($0 + "/") }
        }
    }

    /// The folder, as `SessionProjects.key` writes it: trimmed, no trailing slash.
    static func normal(_ path: String) -> String {
        var root = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while root.count > 1, root.hasSuffix("/") { root.removeLast() }
        return root
    }

    // MARK: Which tasks

    /// A list's open tasks in its own order (done ones left out).
    static func openTasks(in listID: String, of tasks: [TodoTask]) -> [TodoTask] {
        tasks.filter { $0.section == listID && !$0.isDone }.sorted { $0.order < $1.order }
    }

    /// Question first, then finished, then working, then the rest; each in the list's own order.
    static func ordered(_ open: [TodoTask]) -> [TodoTask] {
        let indexed = open.enumerated().map { (index: $0.offset, task: $0.element, state: ProjectTaskState($0.element)) }
        return indexed.sorted { a, b in
            a.state.rawValue != b.state.rawValue ? a.state.rawValue < b.state.rawValue : a.index < b.index
        }.map(\.task)
    }

    /// The block's rows: up to three, but a task that needs you or is finished is never hidden (five at most). `open` is
    /// one list's open tasks. A chip narrows them to its state; then every match shows (still five at most).
    static func rows(_ open: [TodoTask], chip: ProjectTaskState? = nil) -> [TodoTask] {
        let sorted = ordered(open)
        if let chip { return Array(sorted.filter { ProjectTaskState($0) == chip }.prefix(hardCap)) }
        let urgent = sorted.prefix { [.question, .ready].contains(ProjectTaskState($0)) }.count
        return Array(sorted.prefix(min(hardCap, max(shownRows, urgent))))
    }

    /// Chips' counts of one list's open tasks.
    static func counts(_ open: [TodoTask]) -> ProjectChipCounts {
        var out = ProjectChipCounts()
        for task in open {
            switch ProjectTaskState(task) {
            case .question: out.needs += 1
            case .ready: out.ready += 1
            case .working: out.busy += 1
            case .open: break
            }
        }
        return out
    }

    /// Chats and tasks: what a project's chips, pill, card badge and sidebar row say. Sessions' own pill stays chats-only.
    static func sum(chats: ProjectChipCounts, tasks: ProjectChipCounts) -> ProjectChipCounts { chats + tasks }

    /// What a project's pill takes from its tasks: the same three states the chats give it.
    static func states(_ counts: ProjectChipCounts) -> Set<SessionProjectState> {
        var out = Set<SessionProjectState>()
        if counts.needs > 0 { out.insert(.needsYou) }
        if counts.ready > 0 { out.insert(.ready) }
        if counts.busy > 0 { out.insert(.working) }
        return out
    }

    /// The heading's words: "Tasks, 7", or just "Tasks" with none open.
    static func heading(open: Int) -> String { open > 0 ? "Tasks, \(open)" : "Tasks" }

    /// What a narrowed block says when no task matches.
    static func emptyWords(chip: ProjectTaskState?) -> String {
        switch chip {
        case .question: return "No tasks need you"
        case .ready: return "No tasks are new"
        case .working: return "No tasks are working"
        default: return "No open tasks"
        }
    }

    // MARK: Look

    /// The list colour nearest each project colour (`SessionColors.names`' order): a linked list's tile wears it.
    private static let colourOfProject: [TodoListColor] = [.red, .orange, .yellow, .green, .green, .teal, .teal, .blue, .blue,
                                                           .purple, .pink, .pink]

    /// What a linked list's tile shows: the project's symbol (a folder when its icon is an emoji or none) and its colour
    /// (nil when the project has none: the list keeps its own).
    static func listLook(of look: ProjectLook) -> (icon: String, color: TodoListColor?) {
        (look.symbol ?? "folder", look.color.flatMap { colourOfProject.indices.contains($0) ? colourOfProject[$0] : nil })
    }

    // MARK: Names

    /// A name as the match sheet compares it: case, accents and edge spaces folded away.
    static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lists with no project whose folded name is exactly one project's, where that project has no list yet. One pair per
    /// list and per project (the first in order); never fuzzy.
    static func nameMatches(lists: [TodoUserSection], projects: [SessionProjectEntry], tasks: [TodoTask] = []) -> [ProjectListMatch] {
        let taken = Set(lists.compactMap { $0.project.map { normal($0.key) } })
        var usedProjects = Set<String>()
        var out: [ProjectListMatch] = []
        for list in lists where list.project == nil {
            let name = folded(list.name)
            guard !name.isEmpty,
                  let project = projects.first(where: {
                      !$0.isFolder && !usedProjects.contains($0.key) && !taken.contains(normal($0.key)) && folded($0.label) == name
                  }) else { continue }
            usedProjects.insert(project.key)
            out.append(ProjectListMatch(list: list, project: project,
                                        openCount: tasks.filter { $0.section == list.id && !$0.isDone }.count))
        }
        return out
    }

    /// The lists after linking `list` to `project`: the one holding the project before is cleared, as the add-on does in the
    /// same write, so what shows at once is what the gateway keeps.
    static func linking(_ listID: String, to project: TodoProjectLink?, in sections: [TodoUserSection]) -> [TodoUserSection] {
        sections.map { section in
            var section = section
            if section.id == listID { section.project = project }
            else if let project, section.project.map({ normal($0.key) }) == normal(project.key) { section.project = nil }
            return section
        }
    }

    /// The list that already holds `project`, other than `listID`: the move-confirm's "X is on Y".
    static func holder(of key: String, besides listID: String?, in sections: [TodoUserSection]) -> TodoUserSection? {
        sections.first { $0.id != listID && $0.project.map { normal($0.key) } == normal(key) }
    }
}
