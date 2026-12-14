// [tasks-projects] Owner 2026-12-13: "New List: Name + Project". The sheet behind Tasks' New List… when the add-on keeps
// project links: a name, and the project the list is the task list of (projects with no list first, none archived).
// Without links, or with no project to pick, New List stays the name-only question it was.

import SwiftUI
import UIKit

@MainActor @Observable
final class NewTaskListModel {
    let store: TasksStore
    let picks: [ProjectPick]
    var name = "" { didSet { if name != oldValue, !settingName { nameTyped = !name.isEmpty } } }
    var project: ProjectPick? {
        didSet {
            // A project with no name typed yet lends its own: "Demo" for the list of the Demo project.
            guard !nameTyped else { return }
            settingName = true; name = project?.entry.label ?? ""; settingName = false
        }
    }
    private var nameTyped = false
    private var settingName = false
    @ObservationIgnored weak var controller: UIViewController?
    @ObservationIgnored var onMade: ((TodoUserSection) -> Void)?
    private(set) var saving = false

    init(store: TasksStore, picks: [ProjectPick], preselect: ProjectPick? = nil) {
        self.store = store
        self.picks = picks
        project = preselect
        if let preselect { settingName = true; name = preselect.entry.label; settingName = false }
    }

    var clean: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
    var canAdd: Bool { !clean.isEmpty && !saving }

    /// Add waits for a name.
    func bind(_ item: UIBarButtonItem) {
        item.isEnabled = canAdd
        withObservationTracking { _ = canAdd } onChange: { [weak self, weak item] in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let item { self.bind(item) } } }
        }
    }

    /// The list, linked in the same write when a project is picked (it takes the project's icon and colour, the list's own
    /// next colour otherwise).
    func add() {
        guard canAdd else { return }
        saving = true
        let sessions = ProjectTaskLinks.sessionStore()
        let draft = ProjectTasks.newList(id: TodoIDs.local(), label: clean, look: project.flatMap { sessions?.projectLook($0.entry.key) } ?? ProjectLook(),
                                         in: store.sections)
        var made = draft
        if project == nil { made.color = TodoLists.nextColor(store.sections).rawValue; made.icon = nil }
        let link = project.map { TodoProjectLink(key: $0.entry.key, label: $0.entry.label) }
        let next = ProjectTasks.linking(made.id, to: link, in: store.sections + [made])
        Task { [weak self] in
            guard let self else { return }
            let saved = await store.saveSections(next)
            saving = false
            guard let saved, let kept = saved.last(where: { $0.name == made.name }) ?? saved.last else { PagesHaptics.error(); return }
            PagesHaptics.success()
            controller?.dismiss(animated: true) { [onMade] in onMade?(kept) }
        }
    }
}

struct NewTaskListView: View {
    @Bindable var model: NewTaskListModel
    @FocusState private var naming: Bool

    var body: some View {
        Form {
            Section {
                TextField("List Name", text: $model.name)
                    .focused($naming)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .onSubmit { model.add() }
                    .accessibilityIdentifier("tasks.list-new.name")
            }
            .hqSheetRows()

            Section {
                Menu {
                    Button { model.project = nil } label: {
                        if model.project == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
                    }
                    if !model.picks.isEmpty { Divider() }
                    ForEach(model.picks) { pick in
                        Button { model.project = pick } label: {
                            if model.project?.id == pick.id { Label(pick.entry.label, systemImage: "checkmark") } else { Text(pick.entry.label) }
                        }
                    }
                } label: {
                    HStack(spacing: dp(8)) {
                        Text("Project").foregroundStyle(Color.hqLabel)
                        Spacer(minLength: 12)
                        Text(model.project?.entry.label ?? "None").foregroundStyle(Color.hqLabel2).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(Font.hq(.caption2, weight: .semibold)).foregroundStyle(Color.hqLabel3)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("tasks.list-new.project")
            } header: { HQSectionLabel { Text("Project") } } footer: { HQSectionFooter {
                if let holder = model.project?.holder {
                    Text("“\(holder.name)” is on \(model.project?.entry.label ?? "it"). The link moves to this list.")
                } else {
                    Text("A list on a project shows its open tasks on the project’s page.")
                }
            } }
            .hqSheetRows()
        }
        .settingsList()
        .onAppear { naming = model.name.isEmpty }
    }
}

enum NewTaskListSheet {
    /// The sheet, or nil when there is no project to pick (the caller asks for a name alone then).
    static func make(store: TasksStore, onMade: @escaping (TodoUserSection) -> Void) -> UIViewController? {
        guard ProjectTaskLinks.ready() != nil else { return nil }
        let picks = ProjectTaskLinks.picks(for: store)
        guard !picks.isEmpty else { return nil }
        let model = NewTaskListModel(store: store, picks: picks)
        model.onMade = onMade
        let host = UIHostingController(rootView: HQScaledRoot(NewTaskListView(model: model)))
        model.controller = host
        host.title = "New List"
        let add = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak model] _ in model?.add() })
        add.style = .prominent
        add.accessibilityIdentifier = "tasks.list-new.add"
        host.navigationItem.rightBarButtonItem = add
        model.bind(add)
        return ChatSheet.wrap(host, title: "New List", detents: [.medium(), .large()])
    }
}
