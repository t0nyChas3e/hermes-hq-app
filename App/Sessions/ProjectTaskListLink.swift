// [tasks-projects] Owner 2026-12-12: "one home per project". Linking a task list to a project, by hand, in two places
// that say the same words: Project Settings › Task List and the list's Edit › Project. Plus the one-time "Show these
// lists on their projects?" sheet, the list tile wearing the project's look, and a list's way back to its project.
// A project has one list and a list one project: the add-on clears the previous holder in the same write, and
// `ProjectTasks.linking` does it here at once. Nothing here shows without the add-on's `project_links`.

import SwiftUI
import UIKit

@MainActor
enum ProjectTaskLinks {
    /// Tasks on, and an add-on that keeps a list's project: nil shows no link control at all.
    static func ready() -> (store: TasksStore, context: MorePages.Context)? {
        guard let context = MorePages.context, !TasksHub.isOff(context.account) else { return nil }
        let store = TasksHub.store(context)
        store.prepare()
        guard store.projectLinksSupported, store.listsSupported, !store.needsAddOn else { return nil }
        return (store, context)
    }

    static func sessionStore() -> SessionStore? { (MorePages.context?.services as? SessionsServices)?.sessionStore }

    /// The projects a list can be linked to (Home has no folder, so none).
    static func entries() -> [SessionProjectEntry] {
        (sessionStore()?.projectEntries(order: [], bot: nil) ?? []).filter { !$0.isFolder && $0.key != SessionProjects.homeKey }
    }

    static func paths(_ key: String) -> [String] {
        guard let store = sessionStore() else { return [] }
        for (profile, projects) in store.displayProjectsByProfile {
            for project in projects where SessionProjects.key(project, profile: profile) == key { return project.paths }
        }
        return []
    }

    static func pathsByKey() -> [String: [String]] {
        guard let store = sessionStore() else { return [:] }
        var out: [String: [String]] = [:]
        for (profile, projects) in store.displayProjectsByProfile {
            for project in projects { out[SessionProjects.key(project, profile: profile)] = project.paths }
        }
        return out
    }

    /// The project a list is linked to, if it is still there.
    static func project(of list: TodoUserSection) -> SessionProjectEntry? {
        ProjectTasks.project(of: list, among: entries(), pathsByKey: pathsByKey())
    }

    /// A linked list's tile wears its project's icon and colour; an unlinked list, or a link with no project, wears its own.
    static func look(of list: TodoUserSection) -> (icon: String?, color: TodoListColor?) {
        guard list.project != nil, let store = sessionStore(), let entry = project(of: list) else { return (nil, nil) }
        let look = ProjectTasks.listLook(of: store.projectLook(entry.key))
        return (look.icon, look.color)
    }

    /// Saves the lists with `listID` on `project` (nil: on none); the add-on's answer says what was kept.
    @discardableResult
    static func link(_ listID: String, to project: TodoProjectLink?, in store: TasksStore) async -> Bool {
        let next = ProjectTasks.linking(listID, to: project, in: store.sections)
        guard next != store.sections else { return true }
        let saved = await store.saveSections(next) != nil
        if !saved { PagesHaptics.error() }
        return saved
    }

    /// A list's ⋯ › Open Project: the project page its link points at.
    static func openProjectAction(store: TasksStore, listID: String?) -> UIAction? {
        guard store.projectLinksSupported, let listID, let list = store.sections.first(where: { $0.id == listID }),
              list.project != nil, let entry = project(of: list) else { return nil }
        return UIAction(title: "Open Project", image: UIImage(systemName: "folder")) { _ in openProject(entry.key) }
    }

    static func openProject(_ key: String) {
        guard let root = MainTabController.current, let tab = root.placedTab(tagged: HQTab.sessions.rawValue) else { return }
        #if targetEnvironment(macCatalyst)
        if let split = root.split { split.switchPlace(to: tab) { root.show(tab) } } else { root.show(tab) }
        #else
        root.show(tab)
        #endif
        (tab as? UINavigationController)?.popToRootViewController(animated: false)
        root.sessionsViewController.openProjectFromSidebar(key)
    }

    // MARK: The one-time match sheet

    private static func dismissedKey(_ account: GatewayAccount) -> String { "tasks.projectMatch.done.\(account.id)" }

    /// "Show these lists on their projects?": once per gateway, when a list and a project carry the same name. Not Now (or
    /// Show) is remembered, so it never comes back.
    static func offerMatches(from host: UIViewController) {
        guard host.presentedViewController == nil, host.view.window != nil, let ready = ready(), ready.context.canWrite, ready.store.hasList,
              !UserDefaults.standard.bool(forKey: dismissedKey(ready.context.account)) else { return }
        let matches = ProjectTasks.nameMatches(lists: ready.store.sections, projects: entries(), tasks: ready.store.tasks)
        guard !matches.isEmpty else { return }
        let store = ready.store, account = ready.context.account
        var sheet: UIViewController?
        let view = ProjectListMatchSheet(matches: matches) { picked in
            UserDefaults.standard.set(true, forKey: dismissedKey(account))
            sheet?.dismiss(animated: true)
            guard !picked.isEmpty else { return }
            Task {
                var next = store.sections
                for match in picked {
                    next = ProjectTasks.linking(match.list.id, to: TodoProjectLink(key: match.project.key, label: match.project.label), in: next)
                }
                if await store.saveSections(next) == nil { PagesHaptics.error() }
            }
        }
        let controller = UIHostingController(rootView: HQScaledRoot(view))
        let nav = ChatSheet.wrap(controller, title: "Task Lists", detents: [.medium(), .large()])
        sheet = nav
        host.present(nav, animated: true)
    }
}

// MARK: - Match sheet

struct ProjectListMatchSheet: View {
    let matches: [ProjectListMatch]
    var done: ([ProjectListMatch]) -> Void
    @State private var picked: Set<String>

    init(matches: [ProjectListMatch], done: @escaping ([ProjectListMatch]) -> Void) {
        self.matches = matches
        self.done = done
        _picked = State(initialValue: Set(matches.map(\.id)))
    }

    var body: some View {
        List {
            Section {
                ForEach(matches) { match in
                    Button {
                        Haptics.play(.selection)
                        if picked.contains(match.id) { picked.remove(match.id) } else { picked.insert(match.id) }
                    } label: {
                        HStack(spacing: dp(10)) {
                            Image(systemName: picked.contains(match.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(picked.contains(match.id) ? Color.hqTint : Color.hqLabel3)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(match.list.name) → \(match.project.label)").foregroundStyle(Color.hqLabel)
                                Text(match.openCount == 1 ? "1 open task" : "\(match.openCount) open tasks")
                                    .font(Font.hq(.footnote)).foregroundStyle(Color.hqLabel2)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .accessibilityAddTraits(picked.contains(match.id) ? .isSelected : [])
                    .accessibilityIdentifier("tasks.projectMatch.\(match.list.name)")
                }
            } header: { HQSectionLabel { Text("Show these lists on their projects?") } } footer: { HQSectionFooter {
                Text("Each list’s open tasks show on its project’s page. You can change this in Project Settings.")
            } }
            Section {
                Button("Show on Projects") { done(matches.filter { picked.contains($0.id) }) }
                    .disabled(picked.isEmpty)
                    .accessibilityIdentifier("tasks.projectMatch.show")
                Button("Not Now") { done([]) }
                    .foregroundStyle(Color.hqLabel2)
                    .accessibilityIdentifier("tasks.projectMatch.notNow")
            }
        }
        .settingsList()
    }
}

// MARK: - Project Settings › Task List

struct ProjectTaskListSection: View {
    let project: String
    let projectName: String
    var onChange: () -> Void = {}
    @State private var move: Move?

    struct Move: Identifiable {
        var list: TodoUserSection
        var on: String
        var id: String { list.id }
    }

    var body: some View {
        if let ready = ProjectTaskLinks.ready(), ready.context.canWrite, project != SessionProjects.homeKey {
            let store = ready.store
            let current = ProjectTasks.list(forProject: project, paths: ProjectTaskLinks.paths(project), in: store.sections)
            Section {
                Menu {
                    ForEach(store.sections) { list in
                        Button { pick(list, store: store) } label: {
                            if current?.id == list.id { Label(list.name, systemImage: "checkmark") } else { Text(list.name) }
                        }
                    }
                    Divider()
                    Button { Task { await newList(store: store) } } label: { Label("New List", systemImage: "plus") }
                    Button { Task { await clear(current, store: store) } } label: {
                        if current == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
                    }
                } label: {
                    HStack(spacing: dp(8)) {
                        Text("Task List").foregroundStyle(Color.hqLabel)
                        Spacer(minLength: 12)
                        Text(current?.name ?? "None").foregroundStyle(Color.hqLabel2).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(Font.hq(.caption2, weight: .semibold)).foregroundStyle(Color.hqLabel3)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("sessions.projectSettings.taskList")
            } header: { HQSectionLabel { Text("Tasks") } } footer: { HQSectionFooter {
                Text("The list’s open tasks show on this project’s page, above its chats.")
            } }
            .alert(move.map { "\($0.list.name) is on \($0.on). Move it here?" } ?? "",
                   isPresented: Binding(get: { move != nil }, set: { if !$0 { move = nil } }), presenting: move) { pending in
                Button("Move") { Task { await apply(pending.list, store: store) } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var target: TodoProjectLink { TodoProjectLink(key: project, label: projectName) }

    private func pick(_ list: TodoUserSection, store: TasksStore) {
        Haptics.play(.selection)
        if let other = list.project, ProjectTasks.normal(other.key) != ProjectTasks.normal(project) {
            move = Move(list: list, on: ProjectTaskLinks.project(of: list)?.label ?? other.label)
        } else {
            Task { await self.apply(list, store: store) }
        }
    }

    private func apply(_ list: TodoUserSection, store: TasksStore) async {
        if await ProjectTaskLinks.link(list.id, to: target, in: store) { onChange() }
    }

    private func clear(_ list: TodoUserSection?, store: TasksStore) async {
        Haptics.play(.selection)
        guard let list else { return }
        if await ProjectTaskLinks.link(list.id, to: nil, in: store) { onChange() }
    }

    private func newList(store: TasksStore) async {
        Haptics.play(.selection)
        let draft = TodoUserSection(id: TodoIDs.local(), name: String(projectName.prefix(60)),
                                    color: TodoLists.nextColor(store.sections).rawValue)
        let next = ProjectTasks.linking(draft.id, to: target, in: store.sections + [draft])
        if await store.saveSections(next) != nil { onChange() } else { PagesHaptics.error() }
    }
}

// MARK: - Edit List › Project

struct TaskListProjectRow: View {
    @Bindable var model: TaskListEditModel
    @State private var move: (entry: SessionProjectEntry, holder: String)?

    var body: some View {
        let entries = ProjectTaskLinks.entries()
        let resolved = ProjectTasks.project(of: model.draft, among: entries, pathsByKey: ProjectTaskLinks.pathsByKey())
        let lost = model.draft.project != nil && resolved == nil
        Section {
            Menu {
                Button { choose(nil) } label: {
                    if model.draft.project == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
                }
                if !entries.isEmpty { Divider() }
                ForEach(entries) { entry in
                    Button { choose(entry) } label: {
                        if resolved?.key == entry.key { Label(entry.label, systemImage: "checkmark") } else { Text(entry.label) }
                    }
                }
            } label: {
                HStack(spacing: dp(8)) {
                    Text("Project").foregroundStyle(Color.hqLabel)
                    Spacer(minLength: 12)
                    Text(resolved?.label ?? (lost ? "\(model.draft.project?.label ?? "") · Folder Not Found" : "None"))
                        .foregroundStyle(lost ? Color.hqOrange : Color.hqLabel2).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(Font.hq(.caption2, weight: .semibold)).foregroundStyle(Color.hqLabel3)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("tasks.list-edit.project")
        } header: { HQSectionLabel { Text("Project") } } footer: { HQSectionFooter {
            Text(resolved == nil ? "A list on a project shows its open tasks on the project’s page."
                                 : "Its open tasks show on the project’s page, and its tile in Tasks wears the project’s icon and colour.")
        } }
        .alert(move.map { "\($0.entry.label) is on \($0.holder). Move it here?" } ?? "",
               isPresented: Binding(get: { move != nil }, set: { if !$0 { move = nil } })) {
            Button("Move") { if let entry = move?.entry { set(entry) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func choose(_ entry: SessionProjectEntry?) {
        PagesHaptics.selection()
        guard let entry else { model.draft.project = nil; model.save(); return }
        if let holder = ProjectTasks.holder(of: entry.key, besides: model.id, in: model.store.sections) {
            move = (entry, holder.name)
        } else {
            set(entry)
        }
    }

    private func set(_ entry: SessionProjectEntry) {
        model.draft.project = TodoProjectLink(key: entry.key, label: entry.label)
        model.save()
    }
}
