// [tasks-projects] Owner 2026-12-12: "one home per project". Working tasks from a project's page: ＋ New Task (the list is
// made or offered on first use), Work on It (the bot, then the task's chat in the project's folder), Snooze, the swipes,
// the menu, the Mac's hover buttons and keys. The rules are `ProjectTasks` (HermesKit/Model/ProjectTaskRules.swift).

import SwiftUI
import UIKit

/// Where a snooze goes.
enum ProjectTaskSnooze: CaseIterable {
    case tomorrow, nextWeek, pick

    var title: String {
        switch self {
        case .tomorrow: "Tomorrow"
        case .nextWeek: "Next Week"
        case .pick: "Choose Date…"
        }
    }

    var symbol: String {
        switch self {
        case .tomorrow: "sunrise"
        case .nextWeek: "calendar"
        case .pick: "calendar.badge.plus"
        }
    }
}

/// What a task's row can do from the project page: one set for the swipe, the menu and the Mac's hover buttons.
struct ProjectTaskRowActions {
    var tick: () -> Void
    var open: () -> Void
    var work: () -> Void
    var snooze: (ProjectTaskSnooze) -> Void
    var delete: () -> Void
}

extension ProjectTasksBlock {
    // MARK: ＋ New Task

    /// ＋ on the Tasks heading: the usual New Task sheet with the project's list pre-filed. The list is made (named after the
    /// project, with its icon and colour) or, when one of the project's name exists, offered, on the first use.
    func addTask() {
        guard let host, let block, let (store, context) = Self.tasksStore(), context.canWrite else { return }
        Haptics.play(.selection)
        let sessions = ProjectTaskLinks.sessionStore()
        let label = ProjectTaskLinks.entries().first { $0.key == block.key }?.label ?? Self.fallbackLabel(block.key)
        switch ProjectTasks.addPlan(key: block.key, label: label, paths: ProjectTaskLinks.paths(block.key), in: store.sections) {
        case .use(let list):
            presentNewTask(in: list.id, store: store, context: context)
        case .make:
            Task { await linkNewList(label: label, key: block.key, sessions: sessions, store: store, context: context) }
        case .ask(let same):
            let alert = UIAlertController(title: "Use your \(same.name) list?",
                                          message: "Its open tasks will show on this project’s page.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Use", style: .default) { [weak self] _ in
                Task { [weak self] in
                    guard await ProjectTaskLinks.link(same.id, to: TodoProjectLink(key: block.key, label: label), in: store) else { return }
                    self?.presentNewTask(in: same.id, store: store, context: context)
                }
            })
            alert.addAction(UIAlertAction(title: "New List", style: .default) { [weak self] _ in
                Task { [weak self] in await self?.linkNewList(label: label, key: block.key, sessions: sessions, store: store, context: context) }
            })
            alert.preferredAction = alert.actions.first
            host.present(alert, animated: true)
        }
    }

    private static func fallbackLabel(_ key: String) -> String {
        key.split(separator: "/").last.map(String.init) ?? "Project"
    }

    /// Makes the project's list, links it in the same write, and opens the sheet filed in it.
    private func linkNewList(label: String, key: String, sessions: SessionStore?, store: TasksStore, context: MorePages.Context) async {
        let draft = ProjectTasks.newList(id: TodoIDs.local(), label: label, look: sessions?.projectLook(key) ?? ProjectLook(),
                                         in: store.sections)
        let link = TodoProjectLink(key: key, label: label)
        let next = ProjectTasks.linking(draft.id, to: link, in: store.sections + [draft])
        guard let saved = await store.saveSections(next) else { PagesHaptics.error(); return }
        guard let list = ProjectTasks.list(forProject: key, paths: ProjectTaskLinks.paths(key), in: saved) else { return }
        presentNewTask(in: list.id, store: store, context: context)
    }

    private func presentNewTask(in listID: String, store: TasksStore, context: MorePages.Context) {
        guard let host else { return }
        let key = block?.key
        let sheet = NewTodoSheet.make(store: store, bots: context.bots, preferredBot: nil, section: listID) { [weak self, weak host] made in
            // [tasks-projects] Owner 2026-12-13: "the tasks show for a split second, then vanish": a new task has no date, so
            // Today & Needs You dropped it at once. What this page just made stays in the block.
            if let self, let made, let key, let sessions = ProjectTaskLinks.sessionStore() {
                let view = sessions.projectTaskView(key)
                var ids = self.justAdded?.key == key && self.justAdded?.view == view ? self.justAdded?.ids ?? [] : []
                ids.insert(made.id)
                self.justAdded = (key, view, ids)
            }
            host?.reload(animated: true)
        }
        host.present(sheet, animated: true)
    }

    // MARK: Work on It

    /// The row's verb: the task's bot, else the list's, else the project's default, else ask; the task goes to it and its
    /// chat opens (in the project's folder).
    func workOnIt(_ id: String) {
        guard let (store, context) = Self.tasksStore(), context.canWrite, let task = store.task(id) else { return }
        Haptics.play(.selection)
        let list = store.sections.first { $0.id == task.section }
        let ids = context.bots.map(\.id)
        switch ProjectTasks.workBot(task: task, list: list, projectBot: projectDefaultBot(ids), bots: ids) {
        case .bot(let bot): give(id, to: bot, store: store, context: context)
        case .ask: askBot(id, store: store, context: context)
        }
    }

    /// The project's New Chat bot (what its Settings chose, or its only bot), nil to ask.
    private func projectDefaultBot(_ bots: [String]) -> String? {
        guard let key = block?.key, let sessions = ProjectTaskLinks.sessionStore() else { return nil }
        let own = sessions.displayProjectsByProfile.filter { profile, projects in
            projects.contains { SessionProjects.key($0, profile: profile) == key }
        }.keys.sorted()
        return ProjectDefaultBot.resolve(stored: sessions.projectBotChoice(key), own: own, bots: bots)
    }

    private func askBot(_ id: String, store: TasksStore, context: MorePages.Context) {
        guard let host else { return }
        let sheet = UIAlertController(title: "Work on It With…", message: nil, preferredStyle: .actionSheet)
        for bot in PagesNames.scopeChoices(context.bots) {
            sheet.addAction(UIAlertAction(title: bot.name, style: .default) { [weak self] _ in
                self?.give(id, to: bot.id, store: store, context: context)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
        }
        host.present(sheet, animated: true)
    }

    /// Gives the task to `bot` by itself (as the Task Page's Assign › By Itself does) and opens its chat, which asks the bot
    /// to start. A task the bot already has just opens.
    private func give(_ id: String, to bot: String, store: TasksStore, context: MorePages.Context) {
        guard let task = store.task(id) else { return }
        guard ProjectTasks.needsAssign(task, to: bot) else { openTask(id, asking: nil); return }
        let link = TaskChatLinks.link(task, account: context.account)
        let asks = task.helper != bot && (link == nil || link?.profile != bot)
        let model = TodoSheetModel(taskID: id, store: store, context: context)
        if asks { model.onAssigned = { [weak self] words in self?.openTask(id, asking: words) } }
        model.assign(task.whoKind == .together ? .together : .bot, bot: bot)
        if !asks { openTask(id, asking: nil) }
    }

    /// The Task Page (and its chat), and `words` asked in that chat when given.
    func openTask(_ id: String, asking words: String?) {
        guard let host, let (store, context) = Self.tasksStore(), store.task(id) != nil else { return }
        Haptics.play(.soft)
        var beside = false
        #if targetEnvironment(macCatalyst)
        beside = (host.tabBarController as? MainTabController)?.split?.isDouble == true
        #endif
        let page = TodoSheet.page(taskID: id, store: store, context: context, beside: beside)
        let model = TodoSheet.model(of: page)
        model?.onMarkedDone = { [weak self] task in self?.offerUndo(task, store: store) }
        model?.onAssigned = { [weak self] words in self?.openTask(id, asking: words) }
        page.hidesBottomBarWhenPushed = true
        host.openDetail(page) {
            MainActor.assumeIsolated {
                guard let words, let task = store.task(id) else { return }
                TodoSheet.model(of: page)?.openChat(task, question: words)
            }
        }
    }

    // MARK: Snooze

    /// Pushes the task's date out: tomorrow, next week or a day picked. Undo puts the date back.
    func snooze(_ id: String, _ choice: ProjectTaskSnooze) {
        guard let host, let (store, _) = Self.tasksStore(), let task = store.task(id), !store.readOnlyGateway else { return }
        let before = TodoDates.due(task.due)
        switch choice {
        case .tomorrow: move(id, to: Calendar.current.date(byAdding: .day, value: 1, to: Date()), hasTime: false, preserveTime: true, before: before, store: store)
        case .nextWeek: move(id, to: Calendar.current.date(byAdding: .day, value: 7, to: Date()), hasTime: false, preserveTime: true, before: before, store: store)
        case .pick:
            let picker = TodoDatePicker.make(date: before?.date, hasTime: before?.hasTime ?? false, rings: true) { [weak self] date, hasTime in
                self?.move(id, to: date, hasTime: hasTime, preserveTime: false, before: before, store: store)
            }
            host.present(picker, animated: true)
        }
    }

    private func move(_ id: String, to date: Date?, hasTime: Bool, preserveTime: Bool, before: TodoDue?, store: TasksStore) {
        PagesHaptics.selection()
        Task { [weak self] in
            guard await store.reschedule([id], to: date, hasTime: hasTime, preserveTime: preserveTime) else { PagesHaptics.error(); return }
            PagesHaptics.success()
            guard let self, let host = self.host, let title = store.task(id)?.title else { return }
            UndoPill.show(label: "Snoozed", wayBack: "“\(title)” keeps its date", in: host) {
                Task { if await !store.reschedule([id], to: before?.date, hasTime: before?.hasTime ?? false) { PagesHaptics.error() } }
            }
        }
    }

    // MARK: Row actions

    func actions(for id: String) -> ProjectTaskRowActions {
        ProjectTaskRowActions(tick: { [weak self] in self?.tick(id) }, open: { [weak self] in self?.open(id) },
                              work: { [weak self] in self?.workOnIt(id) }, snooze: { [weak self] in self?.snooze(id, $0) },
                              delete: { [weak self] in self?.confirmDelete(id) })
    }

    private func snoozeMenu(_ id: String) -> UIMenu {
        UIMenu(title: "Snooze", image: UIImage(systemName: "moon.zzz"),
               children: ProjectTaskSnooze.allCases.map { choice in
                   UIAction(title: choice.title, image: UIImage(systemName: choice.symbol)) { [weak self] _ in self?.snooze(id, choice) }
               })
    }

    /// The row's menu (long press, right click) and its swipe's More: the same actions as the swipes and the Mac's hover buttons.
    func contextMenu(for key: String) -> UIContextMenuConfiguration? {
        guard let id = Self.taskID(rowKey: key), let (store, _) = Self.tasksStore(), store.task(id) != nil else { return nil }
        return UIContextMenuConfiguration(identifier: key as NSString, previewProvider: nil) { [weak self] _ in self?.menu(for: id) }
    }

    /// Work on It and Mark Done first (what the swipes do), then Open, Snooze and Delete.
    func menu(for id: String) -> UIMenu? {
        guard let (_, context) = Self.tasksStore() else { return nil }
        var main: [UIMenuElement] = []
        if context.canWrite {
            main.append(UIAction(title: "Work on It", image: UIImage(systemName: "bolt")) { [weak self] _ in self?.workOnIt(id) })
            main.append(UIAction(title: "Mark Done", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.tick(id) })
        }
        main.append(UIAction(title: "Open Task", image: UIImage(systemName: "arrow.up.forward.square")) { [weak self] _ in self?.open(id) })
        var more: [UIMenuElement] = []
        if context.canWrite {
            more.append(snoozeMenu(id))
            more.append(UIAction(title: "Delete Task", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.confirmDelete(id)
            })
        }
        return UIMenu(children: [UIMenu(options: .displayInline, children: main), UIMenu(options: .displayInline, children: more)])
    }

    /// Delete asks first (as the Tasks page does): a swipe or a click never deletes by itself.
    func confirmDelete(_ id: String) {
        guard let host, let (store, _) = Self.tasksStore(), let task = store.task(id) else { return }
        let sheet = UIAlertController(title: "Delete “\(task.title)”?", message: "This can’t be undone.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Delete Task", style: .destructive) { _ in
            Task { if await store.delete(id) { PagesHaptics.success() } else { PagesHaptics.error() } }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            let cell = host.cell(forKey: Self.rowKey(id))
            popover.sourceView = cell ?? host.view
            popover.sourceRect = cell?.bounds ?? CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
        }
        host.present(sheet, animated: true)
    }

    /// More, from the swipe: the row's menu hangs off the row as chat rows' does (a sheet where the row is gone).
    private func openMore(_ id: String) {
        guard let menu = menu(for: id) else { return }
        if RowMoreMenu.open(menu, from: host?.cell(forKey: Self.rowKey(id))) { return }
        guard let host else { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        for case let section as UIMenu in menu.children {
            for case let action as UIAction in section.children {
                sheet.addAction(UIAlertAction(title: action.title, style: action.attributes.contains(.destructive) ? .destructive : .default) { _ in
                    action.performWithSender(nil, target: nil)
                })
            }
            for case let sub as UIMenu in section.children where sub.title == "Snooze" {
                for case let choice as UIAction in sub.children {
                    sheet.addAction(UIAlertAction(title: "Snooze: \(choice.title)", style: .default) { _ in choice.performWithSender(nil, target: nil) })
                }
            }
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
        }
        host.present(sheet, animated: true)
    }

    /// Swipe right, as a chat row's leading swipe is the row's own verb: Work on It (a full swipe does it too).
    func leadingSwipe(for key: String) -> UISwipeActionsConfiguration? {
        guard let id = Self.taskID(rowKey: key), let (_, context) = Self.tasksStore(), context.canWrite else { return nil }
        let work = UIContextualAction(style: .normal, title: "Work on It") { [weak self] _, _, finish in
            finish(true)
            self?.workOnIt(id)
        }
        work.image = UIImage(systemName: "bolt.fill")
        work.backgroundColor = HQPalette.tint
        let config = UISwipeActionsConfiguration(actions: [work])
        config.performsFirstActionWithFullSwipe = true
        return config
    }

    /// Swipe left, as a chat row's: Done (outermost; a full swipe does it, with Undo), Delete, More.
    func trailingSwipe(for key: String) -> UISwipeActionsConfiguration? {
        guard let id = Self.taskID(rowKey: key), let (_, context) = Self.tasksStore(), context.canWrite else { return nil }
        let done = UIContextualAction(style: .normal, title: "Done") { [weak self] _, _, finish in
            finish(true)
            self?.tick(id)
        }
        done.image = UIImage(systemName: "checkmark")
        done.backgroundColor = .systemGreen
        let delete = UIContextualAction(style: .normal, title: "Delete") { [weak self] _, _, finish in
            finish(true)
            RowMoreMenu.afterSwipe { self?.confirmDelete(id) }
        }
        delete.image = UIImage(systemName: "trash.fill")
        delete.backgroundColor = .systemRed
        let more = UIContextualAction(style: .normal, title: "More") { [weak self] _, _, finish in
            finish(true)
            RowMoreMenu.afterSwipe { self?.openMore(id) }
        }
        more.image = UIImage(systemName: "ellipsis.circle.fill")
        more.backgroundColor = .systemGray
        let config = UISwipeActionsConfiguration(actions: [done, delete, more])
        config.performsFirstActionWithFullSwipe = true
        return config
    }

    // MARK: Keys (Mac)

    /// The task row the pointer-and-keys focus is on (else the selected one), if there is one.
    var focusedTaskID: String? {
        host?.focusedItemKey.flatMap(Self.taskID(rowKey:))
    }

    /// Space on a task row ticks it off (Undo), where a chat row has no Space.
    func tickFocused() {
        guard let id = focusedTaskID else { return }
        tick(id)
    }

    // MARK: The row's pull request

    /// The mark a task's row draws: its chat's pull request, for a task of a coding project that has a chat. The check is
    /// asked for at most once a minute per task.
    func prState(of task: TodoTask, projectKey: String, sessions: SessionStore?, account: GatewayAccount) -> SessionPRStatus.State? {
        guard let sessions, sessions.isCodingProject(projectKey), let link = TaskChatLinks.link(task, account: account) else { return nil }
        let now = Date()
        if prAsked[task.id].map({ now.timeIntervalSince($0) > 60 }) ?? true {
            prAsked[task.id] = now
            let chat = SessionSummary(id: link.sessionId, profile: link.profile, title: task.title, preview: nil, lastActive: nil,
                                      source: nil, unread: false, isRunning: false)
            Task { await sessions.refreshPullRequests(for: [chat]) }
        }
        return ProjectTasks.prMark(sessions.pullRequest(profile: link.profile, id: link.sessionId))
    }
}

// MARK: - The row

/// A task's row on the project page: the Tasks row, and on the Mac ✓, Snooze and ⋯ under the pointer.
struct ProjectTaskRowView: View {
    var row: TodoRowModel
    var actions: ProjectTaskRowActions
    var canWrite: Bool
    @State private var over = false
    /// [tasks-projects] Owner 2026-12-17 (polish): every row in the block stands as tall as one with a bot's line, so a
    /// one-line task does not sit 10 pt tighter than its neighbours. Follows the text size; the Mac's rows are one line.
    @ScaledMetric(relativeTo: .callout) private var pitch: CGFloat = 55

    var body: some View {
        TodoRowView(row: row, toggle: actions.tick, open: actions.open)
            .frame(minHeight: DeviceWord.isMac ? nil : HQFont.scaled(pitch), alignment: .leading)
            .overlay(alignment: .trailing) {
                if DeviceWord.isMac, canWrite, !row.ticking { hover }
            }
            .onHover { over = $0 }
            .onDisappear { over = false }
            .accessibilityAction(named: "Work on It") { actions.work() }
            .accessibilityAction(named: "Snooze Until Tomorrow") { actions.snooze(.tomorrow) }
    }

    /// Kept in the row (clear, and not tappable) while the pointer is away, so a menu that is open stays.
    private var hover: some View {
        ProjectTaskHoverBar(actions: actions)
            .opacity(over ? 1 : 0)
            .allowsHitTesting(over)
    }
}

/// ✓, Work on It, Snooze and ⋯: what a task's row offers under the Mac's pointer.
struct ProjectTaskHoverBar: View {
    var actions: ProjectTaskRowActions

    var body: some View {
        HStack(spacing: dp(2)) {
            Button(action: actions.tick) { glyph("checkmark") }
                .buttonStyle(.plain)
                .help("Mark Done")
                .accessibilityLabel("Mark Done")
                .accessibilityIdentifier("task-row.hover.done")
            Button(action: actions.work) { glyph("bolt") }
                .buttonStyle(.plain)
                .help("Work on It")
                .accessibilityLabel("Work on It")
                .accessibilityIdentifier("task-row.hover.work")
            Menu {
                ForEach(ProjectTaskSnooze.allCases, id: \.self) { choice in
                    Button(choice.title, systemImage: choice.symbol) { actions.snooze(choice) }
                }
            } label: { glyph("moon.zzz") }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .help("Snooze")
                .accessibilityLabel("Snooze")
                .accessibilityIdentifier("task-row.hover.snooze")
            Menu {
                Button("Open Task", systemImage: "arrow.up.forward.square", action: actions.open)
                Divider()
                Button("Delete Task", systemImage: "trash", role: .destructive, action: actions.delete)
            } label: { glyph("ellipsis") }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .help("More Actions")
                .accessibilityLabel("More Actions")
                .accessibilityIdentifier("task-row.hover.more")
        }
        .padding(.horizontal, dp(4))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: dp(8)))
        .padding(.trailing, ListGutter.side)
    }

    private func glyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(Font.hq(.subheadline))
            .foregroundStyle(Color.hqLabel2)
            .frame(width: HQFont.scaled(26), height: HQFont.scaled(24))
            .contentShape(Rectangle())
    }
}
