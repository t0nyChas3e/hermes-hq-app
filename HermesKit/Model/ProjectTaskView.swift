// [tasks-projects] Owner 2026-12-13: "the Tasks block gets its own Filter and Sort … remembered per project". What a project
// page's Tasks block shows (Show), in what order (Sort), and for whom or under which tag. Pure: the menu, the stored
// string and every rule are unit-tested (Tests/Sessions/ProjectTaskViewTests).

import Foundation

/// Which open tasks the block lists. `todayAndNeedsYou` is the default.
nonisolated enum ProjectTaskShow: String, CaseIterable, Sendable {
    case todayAndNeedsYou = "today-needs", allOpen = "all", needsYou = "needs", today, upcoming, hidden

    var title: String {
        switch self {
        case .todayAndNeedsYou: "Today & Needs You"
        case .allOpen: "All Open"
        case .needsYou: "Needs You"
        case .today: "Today"
        case .upcoming: "Upcoming"
        case .hidden: "Hidden"
        }
    }
}

/// How the shown tasks are ordered. `smart` is the block's own order: needs you, finished, working, the rest.
nonisolated enum ProjectTaskSort: String, CaseIterable, Sendable {
    case smart, due, priority, listOrder = "list", newest

    var title: String {
        switch self {
        case .smart: "Smart"
        case .due: "Due Date"
        case .priority: "Priority"
        case .listOrder: "List Order"
        case .newest: "Newest"
        }
    }
}

/// One project's choices. Stored as one short string (`show=…;sort=…;who=…;tag=…`) so it syncs like the other project prefs;
/// a part that is the default is left out, and nothing stored means all defaults.
nonisolated struct ProjectTaskView: Hashable, Sendable {
    var show: ProjectTaskShow = .todayAndNeedsYou
    var sort: ProjectTaskSort = .smart
    /// Only tasks of this kind (mine, a bot's, together); nil: everyone's.
    var who: TodoWho?
    /// Only tasks with this tag (folded, so "Home" and "home" are one); nil: any.
    var tag: String?

    static let standard = ProjectTaskView()

    var isStandard: Bool { self == .standard }
    var hidden: Bool { show == .hidden }
    /// Who or tag narrows the list (the empty words then say so).
    var narrowed: Bool { who != nil || tag != nil }

    // MARK: Stored form

    var raw: String {
        var parts: [String] = []
        if show != .todayAndNeedsYou { parts.append("show=\(show.rawValue)") }
        if sort != .smart { parts.append("sort=\(sort.rawValue)") }
        if let who { parts.append("who=\(who.rawValue)") }
        if let tag, !tag.isEmpty { parts.append("tag=\(tag.replacingOccurrences(of: ";", with: " "))") }
        return parts.joined(separator: ";")
    }

    init(show: ProjectTaskShow = .todayAndNeedsYou, sort: ProjectTaskSort = .smart, who: TodoWho? = nil, tag: String? = nil) {
        self.show = show; self.sort = sort; self.who = who; self.tag = tag
    }

    /// Anything unreadable reads as the default for that part.
    init(raw: String?) {
        for part in (raw ?? "").split(separator: ";") {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = part[..<eq], value = String(part[part.index(after: eq)...])
            switch key {
            case "show": show = ProjectTaskShow(rawValue: value) ?? .todayAndNeedsYou
            case "sort": sort = ProjectTaskSort(rawValue: value) ?? .smart
            case "who": who = TodoWho(rawValue: value)
            case "tag": tag = value.isEmpty ? nil : value
            default: break
            }
        }
    }
}

nonisolated extension ProjectTasks {
    // MARK: Filter

    /// A task that needs you: a bot's question, or a bot's finished part waiting for you.
    static func needsYou(_ task: TodoTask) -> Bool { [.question, .ready].contains(ProjectTaskState(task)) }

    private static func day(_ raw: String?, calendar: Calendar) -> Date? {
        TodoDates.due(raw, calendar: calendar).map { calendar.startOfDay(for: $0.date) }
    }

    /// Today's work: due today or before, or, with no due date, started by now. A task due later is not today's, even
    /// when it has started (it is Upcoming).
    static func isToday(_ task: TodoTask, now: Date, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        if let due = day(task.due, calendar: calendar) { return due <= today && startsByNow(task, today: today, calendar: calendar) }
        return task.starts != nil && startsByNow(task, today: today, calendar: calendar)
    }

    /// Later: due after today, or not started yet.
    static func isUpcoming(_ task: TodoTask, now: Date, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        if !startsByNow(task, today: today, calendar: calendar) { return true }
        return day(task.due, calendar: calendar).map { $0 > today } ?? false
    }

    private static func startsByNow(_ task: TodoTask, today: Date, calendar: Calendar) -> Bool {
        day(task.starts, calendar: calendar).map { $0 <= today } ?? true
    }

    /// The tags the list's tasks carry, folded and sorted (what Filter › Tag offers).
    static func tags(in open: [TodoTask]) -> [String] {
        Array(Set(open.flatMap(\.tags).map(foldedTag).filter { !$0.isEmpty })).sorted()
    }

    static func foldedTag(_ tag: String) -> String { folded(tag) }

    /// `open` narrowed by the view's Show, Who and Tag. Hidden shows nothing.
    static func filtered(_ open: [TodoTask], view: ProjectTaskView, now: Date, calendar: Calendar = .current) -> [TodoTask] {
        open.filter { task in
            if let who = view.who, task.whoKind != who { return false }
            if let tag = view.tag, !task.tags.map(foldedTag).contains(foldedTag(tag)) { return false }
            switch view.show {
            case .hidden: return false
            case .allOpen: return true
            case .needsYou: return needsYou(task)
            case .today: return isToday(task, now: now, calendar: calendar)
            case .todayAndNeedsYou: return needsYou(task) || isToday(task, now: now, calendar: calendar)
            case .upcoming: return isUpcoming(task, now: now, calendar: calendar)
            }
        }
    }

    // MARK: Sort

    /// `tasks` in the view's order. Every order breaks a tie by the list's own order, then the id, so it never shuffles.
    static func sorted(_ tasks: [TodoTask], by sort: ProjectTaskSort, calendar: Calendar = .current) -> [TodoTask] {
        func own(_ a: TodoTask, _ b: TodoTask) -> Bool { (a.order, a.id) < (b.order, b.id) }
        func due(_ t: TodoTask) -> Date { TodoDates.due(t.due, calendar: calendar)?.date ?? .distantFuture }
        func rank(_ t: TodoTask) -> Int { t.priority == 0 ? 4 : t.priority }
        func created(_ t: TodoTask) -> Date { TodoDates.moment(t.createdAt) ?? .distantPast }
        switch sort {
        case .smart: return ordered(tasks.sorted(by: own))
        case .listOrder: return tasks.sorted(by: own)
        case .due: return tasks.sorted { due($0) != due($1) ? due($0) < due($1) : own($0, $1) }
        case .priority: return tasks.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : own($0, $1) }
        case .newest: return tasks.sorted { created($0) != created($1) ? created($0) > created($1) : own($0, $1) }
        }
    }

    // MARK: Rows

    /// The block's rows: the open tasks the view lets through, in its order, up to three, widened to the number
    /// that need you (five at most). A header chip overrides Show: it lists every task in its state (five at most).
    /// `keeping`: tasks this page just made. A new task has no date, so Today & Needs You would drop it the moment it was
    /// filed ("it showed for a split second, then vanished"); these stay in the block, whatever the view, until the view changes.
    static func rows(_ open: [TodoTask], view: ProjectTaskView, chip: ProjectTaskState? = nil, now: Date,
                     calendar: Calendar = .current, keeping: Set<String> = []) -> [TodoTask] {
        guard !view.hidden else { return [] }
        if chip == nil, !keeping.isEmpty {
            let ordered = sorted(filtered(open, view: view, now: now, calendar: calendar), by: view.sort, calendar: calendar)
            let limit = min(hardCap, max(shownRows, ordered.filter(needsYou).count))
            let head = Array(ordered.prefix(limit))
            let missing = open.filter { keeping.contains($0.id) && !head.contains($0) }
            guard !missing.isEmpty else { return head }
            return sorted(Array(head.prefix(max(0, limit - missing.count))) + missing, by: view.sort, calendar: calendar)
        }
        if let chip {
            var wide = view; wide.show = .allOpen
            let state = filtered(open, view: wide, now: now, calendar: calendar).filter { ProjectTaskState($0) == chip }
            return Array(sorted(state, by: view.sort, calendar: calendar).prefix(hardCap))
        }
        let ordered = sorted(filtered(open, view: view, now: now, calendar: calendar), by: view.sort, calendar: calendar)
        let urgent = ordered.filter(needsYou).count
        return Array(ordered.prefix(min(hardCap, max(shownRows, urgent))))
    }

    /// What a narrowed block says when nothing matches (the foot still says "All Tasks, N").
    static func emptyWords(view: ProjectTaskView, chip: ProjectTaskState?) -> String {
        if chip != nil { return emptyWords(chip: chip) }
        if view.narrowed { return "No tasks match" }
        switch view.show {
        case .todayAndNeedsYou, .today: return "Nothing for today"
        case .upcoming: return "Nothing upcoming"
        case .needsYou: return "No tasks need you"
        case .allOpen, .hidden: return "No open tasks"
        }
    }

    /// The foot: "All Tasks, 7" (open tasks), kept in every state once the project has a list.
    static func allTasksWords(open: Int) -> String { "All Tasks, \(open)" }

    // MARK: Menu words

    /// One line for the Tasks submenu: "Today & Needs You · Smart", plus who and tag when set.
    static func summary(_ view: ProjectTaskView) -> String {
        var parts = [view.show.title, view.sort.title]
        if let who = view.who { parts.append(whoTitle(who)) }
        if let tag = view.tag { parts.append("#\(tag)") }
        return parts.joined(separator: " · ")
    }

    static func whoTitle(_ who: TodoWho) -> String {
        switch who {
        case .me: "Mine"
        case .bot: "Bots"
        case .together: "Together"
        }
    }
}
