// [tasks-projects] Owner 2026-12-12: "one home per project". The Tasks block on a project's page: the open tasks of the
// list linked to the project, above its chats. It lives in the page's own section of the diffable snapshot (so the
// list's section numbers never shift), as a heading, up to five task rows, and a foot. The rules (which list, which
// rows, the counts) are `ProjectTasks` in HermesKit; this file draws them and opens what is tapped.

import SwiftUI
import UIKit

@MainActor
final class ProjectTasksBlock {
    /// What the block says for the page on show.
    struct Block {
        var key: String
        var listID: String?
        var heading: String
        var folded: Bool
        var rows: [TodoRowModel]
        /// A dim line: "No open tasks", "No tasks need you".
        var note: String?
        /// "All Tasks, 7": the foot that pushes the list.
        var allWords: String?
        var failed: Bool
        var canAdd: Bool
    }

    static let headKey = "\u{1F}tasks-head"
    static let noteKey = "\u{1F}tasks-note"
    static let footKey = "\u{1F}tasks-foot"
    static func rowKey(_ id: String) -> String { "\u{1F}task\u{1F}" + id }
    static func isKey(_ key: String) -> Bool { key.hasPrefix("\u{1F}task") }
    /// The heading and the dim note are not taps (the heading's own buttons are).
    static func selectable(_ key: String) -> Bool { key != headKey && key != noteKey }
    static func taskID(rowKey key: String) -> String? {
        let prefix = "\u{1F}task\u{1F}"
        return key.hasPrefix(prefix) ? String(key.dropFirst(prefix.count)) : nil
    }

    private weak var host: SessionsViewController?
    private(set) var block: Block?
    private var signs: [String: Int] = [:]
    private var ticking = Set<String>()
    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private var readFor: ObjectIdentifier?

    init(host: SessionsViewController) {
        self.host = host
        // Tasks changed anywhere (a tick, a bot's answer, a read): the page draws again.
        observer = NotificationCenter.default.addObserver(forName: TasksHub.listDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let host = self?.host else { return }
                #if targetEnvironment(macCatalyst)
                (host.tabBarController as? MainTabController)?.split?.macSidebar.sessionsProjectsChanged()   // the rail's badge
                #endif
                guard host.isViewLoaded, host.view.window != nil else { return }
                host.setNeedsReload(animated: false)
            }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    // MARK: Data

    /// The gateway's task store, once Tasks is on and the add-on keeps project links; nil shows nothing at all.
    private static func tasksStore() -> (store: TasksStore, context: MorePages.Context)? {
        guard let context = MorePages.context, !TasksHub.isOff(context.account) else { return nil }
        let store = TasksHub.store(context)
        store.prepare()
        guard !store.needsAddOn else { return nil }
        return (store, context)
    }

    private static func paths(_ key: String, in store: SessionStore?) -> [String] {
        guard let store else { return [] }
        for (profile, projects) in store.displayProjectsByProfile {
            for project in projects where SessionProjects.key(project, profile: profile) == key { return project.paths }
        }
        return []
    }

    private static func linkedKey(_ account: GatewayAccount) -> String { "tasks.projectLinked.\(account.id)" }

    /// A project's tasks counted for its chips, pill, card and sidebar row (chats are counted elsewhere).
    static func counts(forProject key: String, sessions: SessionStore?) -> ProjectChipCounts {
        guard key != SessionProjects.homeKey, let (store, _) = tasksStore(), store.projectLinksSupported, store.hasList,
              let list = ProjectTasks.list(forProject: key, paths: paths(key, in: sessions), in: store.sections) else { return .zero }
        return ProjectTasks.counts(ProjectTasks.openTasks(in: list.id, of: store.tasks))
    }

    /// Adds the tasks to the chats' counts on the project page's header, a project's card and its pill (one place for all).
    func withTaskCounts(_ groups: [SessionGroup], sessions: SessionStore?) -> [SessionGroup] {
        guard Self.tasksStore()?.store.projectLinksSupported == true else { return groups }
        return groups.map { group in
            guard let key = group.id == SessionListPipeline.pageId ? group.pageKey : SessionListPipeline.projectKey(group.id) else { return group }
            let tasks = Self.counts(forProject: key, sessions: sessions)
            guard tasks != .zero else { return group }
            var group = group
            group.needs += tasks.needs; group.ready += tasks.ready; group.busy += tasks.busy
            if tasks.busy > 0 { group.working = true }
            return group
        }
    }

    /// The pills' states from tasks, by project key.
    static func pillStates(_ entries: [SessionProjectEntry], sessions: SessionStore?) -> [String: Set<SessionProjectState>] {
        var out: [String: Set<SessionProjectState>] = [:]
        for entry in entries {
            let states = ProjectTasks.states(counts(forProject: entry.key, sessions: sessions))
            if !states.isEmpty { out[entry.key] = states }
        }
        return out
    }

    /// Sidebar rows: the chats' counts plus the tasks'.
    static func addCounts(to counts: inout [String: (total: Int, needs: Int, busy: Int, ready: Int)], keys: [String], sessions: SessionStore?) {
        for key in keys {
            let tasks = Self.counts(forProject: key, sessions: sessions)
            guard tasks != .zero else { continue }
            var entry = counts[key] ?? (0, 0, 0, 0)
            entry.needs += tasks.needs; entry.ready += tasks.ready; entry.busy += tasks.busy
            counts[key] = entry
        }
    }

    // MARK: The snapshot

    private func foldKey(account: GatewayAccount) -> String { "tasks.projectFolded.\(account.id)" }

    private func isFolded(_ key: String, account: GatewayAccount) -> Bool {
        (UserDefaults.standard.dictionary(forKey: foldKey(account: account))?[key] as? Bool) ?? false
    }

    private func setFolded(_ folded: Bool, _ key: String, account: GatewayAccount) {
        var all = UserDefaults.standard.dictionary(forKey: foldKey(account: account)) ?? [:]
        all[key] = folded ? true : nil
        UserDefaults.standard.set(all, forKey: foldKey(account: account))
    }

    /// The items the page's section gets after its header: the heading, the rows, a note and the foot. Nothing on an old
    /// add-on, with Tasks off, off a project page, or for Home.
    func items(pageKey: String?, sessions: SessionStore?, chip: SessionStatusChip?) -> [String] {
        block = nil
        defer { signs = Dictionary(uniqueKeysWithValues: allKeys.map { ($0, sign($0)) }) }
        guard let key = pageKey, key != SessionProjects.homeKey, let (store, context) = Self.tasksStore() else { return [] }
        if readFor != ObjectIdentifier(store) {
            readFor = ObjectIdentifier(store)
            Task { await store.refresh() }
        }
        let linkedMemory = Set(UserDefaults.standard.stringArray(forKey: Self.linkedKey(context.account)) ?? [])
        // Failed: the list never came, and this project had one before.
        guard store.hasList else {
            guard store.error != nil, linkedMemory.contains(key) else { return [] }
            block = Block(key: key, listID: nil, heading: "Tasks", folded: false, rows: [], note: nil, allWords: nil, failed: true, canAdd: false)
            return [Self.headKey, Self.footKey]
        }
        guard store.projectLinksSupported else { return [] }
        let wanted: ProjectTaskState?
        switch chip {
        case .needsYou: wanted = .question
        case .new: wanted = .ready
        case .working: wanted = .working
        case .done: return []
        case nil: wanted = nil
        }
        // The one-time "Show these lists on their projects?" sheet, once the page has drawn.
        DispatchQueue.main.async { [weak host] in if let host { ProjectTaskLinks.offerMatches(from: host) } }
        let list = ProjectTasks.list(forProject: key, paths: Self.paths(key, in: sessions), in: store.sections)
        if list != nil, !linkedMemory.contains(key) {
            UserDefaults.standard.set(Array(linkedMemory.union([key])), forKey: Self.linkedKey(context.account))
        }
        let open = list.map { ProjectTasks.openTasks(in: $0.id, of: store.tasks) } ?? []
        let shown = ProjectTasks.rows(open, chip: wanted)
        let narrowed = wanted == nil ? open.count : open.filter { ProjectTaskState($0) == wanted }.count
        let now = Date()
        let heads = Dictionary(context.bots.map { ($0.id, $0.head) }, uniquingKeysWith: { first, _ in first })
        let name: (String?) -> String = { [bots = context.bots] in PagesNames.botName($0 ?? "default", bots: bots) }
        let rows = shown.map { task in
            TodoRowModel.make(task, kind: .open, now: now, botName: name, head: task.helper.flatMap { heads[$0] ?? nil },
                              ticking: ticking.contains(task.id))
        }
        let done = list.map { list in store.tasks.filter { $0.section == list.id && $0.isDone }.count } ?? 0
        let all = list != nil && (open.count > shown.count || (wanted == nil && done > 0))
        let needsYou = open.contains { ProjectTaskState($0) == .question }
        block = Block(key: key, listID: list?.id, heading: ProjectTasks.heading(open: narrowed),
                      folded: isFolded(key, account: context.account) && !needsYou, rows: rows,
                      note: shown.isEmpty ? ProjectTasks.emptyWords(chip: wanted) : nil,
                      allWords: all ? "All Tasks, \(open.count)" : nil, failed: false,
                      canAdd: list != nil && context.canWrite)
        return allKeys
    }

    /// Every item the block has now, in order.
    var allKeys: [String] {
        guard let block else { return [] }
        var keys = [Self.headKey]
        guard !block.folded else { return keys }
        keys += block.rows.map { Self.rowKey($0.id) }
        if block.note != nil { keys.append(Self.noteKey) }
        if block.allWords != nil || block.failed { keys.append(Self.footKey) }
        return keys
    }

    private func sign(_ key: String) -> Int {
        guard let block else { return 0 }
        var hasher = Hasher()
        switch key {
        case Self.headKey: hasher.combine(block.heading); hasher.combine(block.folded); hasher.combine(block.canAdd); hasher.combine(block.failed)
        case Self.noteKey: hasher.combine(block.note)
        case Self.footKey: hasher.combine(block.allWords); hasher.combine(block.failed)
        default: if let id = Self.taskID(rowKey: key), let row = block.rows.first(where: { $0.id == id }) { hasher.combine(row) }
        }
        return hasher.finalize()
    }

    /// The block's items whose words changed since the last snapshot: drawn again in place.
    func changedKeys(previous: [String: Int]) -> [String] {
        allKeys.filter { previous[$0] != nil && previous[$0] != sign($0) }
    }

    /// The signs of the last snapshot (kept by the caller until the next).
    var lastSigns: [String: Int] { signs }

    // MARK: Cells

    func registrations() -> (head: UICollectionView.CellRegistration<UICollectionViewListCell, String>,
                             row: UICollectionView.CellRegistration<UICollectionViewListCell, String>,
                             note: UICollectionView.CellRegistration<UICollectionViewListCell, String>,
                             foot: UICollectionView.CellRegistration<UICollectionViewListCell, String>) {
        func style(_ cell: UICollectionViewListCell, selectable: Bool) {
            cell.configurationUpdateHandler = { cell, state in
                var state = state
                if !selectable { state.isSelected = false; state.isHighlighted = false }
                #if targetEnvironment(macCatalyst)
                if DeviceWord.isMac { cell.backgroundConfiguration = MacListFocus.background(cell, state); return }
                #endif
                if Theme.isDesktop { cell.backgroundConfiguration = DesktopLayout.rowBackground(state); return }
                var background = UIBackgroundConfiguration.clear()
                background.backgroundColor = state.isHighlighted || state.isSelected ? HQPalette.cellPressed : .clear
                cell.backgroundConfiguration = background
            }
        }
        let head = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, _ in
            guard let self, let block = self.block else { return }
            let view = ProjectTasksHeadView(heading: block.heading, folded: block.folded, foldable: !block.failed, canAdd: block.canAdd,
                                            onFold: { [weak self] in self?.toggleFold() }, onAdd: { [weak self] in self?.newTask() })
            cell.contentConfiguration = UIHostingConfiguration { view }.hqMargins().margins(.all, 0).minSize(height: 0)
            cell.accessibilityIdentifier = "sessions.projectTasks.head"
            style(cell, selectable: false)
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, key in
            guard let self, let id = Self.taskID(rowKey: key), let model = self.block?.rows.first(where: { $0.id == id }) else { return }
            cell.contentConfiguration = UIHostingConfiguration {
                TodoRowView(row: model, toggle: { [weak self] in self?.tick(id) }, open: { [weak self] in self?.open(id) })
            }.hqMargins().margins(.all, 0).minSize(height: 0)
            cell.accessibilityIdentifier = "task-row-\(model.title)"
            style(cell, selectable: true)
        }
        let note = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, _ in
            guard let self, let words = self.block?.note else { return }
            cell.contentConfiguration = UIHostingConfiguration { ProjectTasksLineView(words: words, dim: true) }
                .hqMargins().margins(.all, 0).minSize(height: 0)
            cell.accessibilityIdentifier = "sessions.projectTasks.note"
            style(cell, selectable: false)
        }
        let foot = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, _ in
            guard let self, let block = self.block else { return }
            let words = block.failed ? "Tasks didn’t load · Try Again" : block.allWords ?? ""
            cell.contentConfiguration = UIHostingConfiguration { ProjectTasksLineView(words: words, dim: false, chevron: !block.failed) }
                .hqMargins().margins(.all, 0).minSize(height: 0)
            cell.accessibilityIdentifier = "sessions.projectTasks.foot"
            style(cell, selectable: true)
        }
        return (head, row, note, foot)
    }

    // MARK: Taps

    /// A tap on one of the block's items. True when it was ours.
    func select(_ key: String) -> Bool {
        guard Self.isKey(key) else { return false }
        if let id = Self.taskID(rowKey: key) { open(id) }
        else if key == Self.footKey { block?.failed == true ? retry() : openList() }
        return true
    }

    private func toggleFold() {
        guard let block, let context = MorePages.context else { return }
        Haptics.play(.selection)
        setFolded(!block.folded, block.key, account: context.account)
        host?.reload(animated: true)
    }

    private func retry() {
        guard let (store, _) = Self.tasksStore() else { return }
        Haptics.play(.selection)
        Task { await store.refresh(force: true) }
    }

    private func openList() {
        guard let host, let id = block?.listID, let (store, context) = Self.tasksStore() else { return }
        Haptics.play(.selection)
        let page = TasksViewController(store: store, context: context, pinnedView: .list(id))
        host.navigationController?.pushViewController(page, animated: true)
    }

    private func open(_ id: String) {
        guard let host, let (store, context) = Self.tasksStore(), store.task(id) != nil else { return }
        Haptics.play(.soft)
        var beside = false
        #if targetEnvironment(macCatalyst)
        beside = (host.tabBarController as? MainTabController)?.split?.isDouble == true
        #endif
        let page = TodoSheet.page(taskID: id, store: store, context: context, beside: beside)
        TodoSheet.model(of: page)?.onMarkedDone = { [weak self] task in self?.offerUndo(task, store: store) }
        page.hidesBottomBarWhenPushed = true
        host.openDetail(page)
    }

    private func newTask() {
        guard let host, let id = block?.listID, let (store, context) = Self.tasksStore() else { return }
        Haptics.play(.selection)
        let sheet = NewTodoSheet.make(store: store, bots: context.bots, preferredBot: nil, section: id) { [weak host] _ in
            host?.reload(animated: true)
        }
        host.present(sheet, animated: true)
    }

    /// The circle: done at once (it leaves the block), with Undo.
    private func tick(_ id: String) {
        guard let (store, _) = Self.tasksStore(), let task = store.task(id), !ticking.contains(id) else { return }
        PagesHaptics.success()
        ticking.insert(id)
        host?.reload(animated: false)
        HQAnnounce.say("Done: \(task.title)")
        Task { [weak self] in
            let saved = await store.setDone(id, true)
            guard let self else { return }
            self.ticking.remove(id)
            if saved { self.offerUndo(task, store: store) } else { PagesHaptics.error() }
            self.host?.reload(animated: true)
        }
    }

    /// A repeating task has already rolled to its next date: no Undo for it, as in Tasks.
    private func offerUndo(_ task: TodoTask, store: TasksStore) {
        guard task.repeatRule == nil || task.whoKind == .bot else { return }
        UndoPill.show(label: "Marked Done", wayBack: "“\(task.title)” is back on the list", in: host) {
            Task { if await !store.setDone(task.id, false) { PagesHaptics.error() } }
        }
    }
}

// MARK: - Views

/// "Tasks, 7" with its fold, and ＋ for a new task in the linked list.
struct ProjectTasksHeadView: View {
    var heading: String
    var folded: Bool
    var foldable = true
    var canAdd: Bool
    var onFold: () -> Void
    var onAdd: () -> Void

    var body: some View {
        HStack(spacing: dp(6)) {
            Button(action: onFold) {
                HStack(spacing: dp(6)) {
                    Text(heading)
                        .font(Font.hq(.subheadline, weight: .semibold))
                        .foregroundStyle(Color.hqLabel)
                        .lineLimit(1)
                    if foldable {
                        Image(systemName: "chevron.down")
                            .font(Font.hq(.caption2, weight: .semibold))
                            .foregroundStyle(Color.hqLabel3)
                            .rotationEffect(.degrees(folded ? -90 : 0))
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: dp(44))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!foldable)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(foldable ? (folded ? "Shows the tasks" : "Hides the tasks") : "")
            if canAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(Font.hq(.subheadline, weight: .semibold))
                        .foregroundStyle(Color.hqLabel2)
                        .frame(width: dp(44), height: dp(44))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New Task")
            }
        }
        .padding(.leading, ListGutter.side)
        .padding(.trailing, canAdd ? 0 : ListGutter.side)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A one-line row under the tasks: a dim note, or "All Tasks, 7 ›" / "Tasks didn’t load · Try Again".
struct ProjectTasksLineView: View {
    var words: String
    var dim: Bool
    var chevron = false

    var body: some View {
        HStack(spacing: dp(6)) {
            Text(words)
                .font(Font.hq(.footnote))
                .foregroundStyle(dim ? Color.hqLabel3 : Color.hqLabel2)
                .lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(Font.hq(.caption2, weight: .semibold))
                    .foregroundStyle(Color.hqLabel3)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, dp(10))
        .padding(.horizontal, ListGutter.side)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(dim ? [] : .isButton)
    }
}
