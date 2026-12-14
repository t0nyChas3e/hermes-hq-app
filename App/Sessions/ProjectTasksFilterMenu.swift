// [tasks-projects] Owner 2026-12-13: "the Tasks block gets its own Filter and Sort, in the project page's Filter menu".
// A "Tasks" section at the top of that menu on a project that has a list: Show, Sort By, Who, Tag. Hidden takes the block
// off the page; the same menu then offers Show Tasks. The rules and the stored choice are `ProjectTaskView`.

import UIKit

extension ProjectTasksBlock {
    /// The Tasks section of the page's Filter menu, or nil where the page has no tasks (Home, a project with no list, an old add-on).
    func filterMenu(pageKey: String?, sessions: SessionStore?, changed: @escaping () -> Void) -> UIMenuElement? {
        guard let key = pageKey, key != SessionProjects.homeKey, let sessions, let (store, _) = Self.tasksStore(),
              store.projectLinksSupported else { return nil }
        let view = sessions.projectTaskView(key)
        let list = ProjectTasks.list(forProject: key, paths: ProjectTaskLinks.paths(key), in: store.sections)
        guard list != nil || view.hidden else { return nil }
        func set(_ next: ProjectTaskView) {
            Haptics.play(.selection)
            sessions.setProjectTaskView(key, next)
            changed()
        }
        if view.hidden {
            var shown = view; shown.show = ProjectTaskView.standard.show
            let action = UIAction(title: "Show Tasks", image: UIImage(systemName: "checklist"),
                                  identifier: UIAction.Identifier("sessions.filter.tasks.show")) { _ in set(shown) }
            action.accessibilityIdentifier = "sessions.filter.tasks.show"
            return UIMenu(title: "Tasks", identifier: UIMenu.Identifier("sessions.filter.tasks"), options: .displayInline, children: [action])
        }
        func pick<T: Equatable>(_ title: String, _ id: String, symbol: String, current: T, options: [(String, T)],
                                apply: @escaping (inout ProjectTaskView, T) -> Void) -> UIMenu {
            let menu = UIMenu(title: title, image: UIImage(systemName: symbol), identifier: UIMenu.Identifier(id), options: .singleSelection,
                              children: options.map { name, value in
                let item = UIAction(title: name, state: value == current ? .on : .off) { _ in
                    var next = view; apply(&next, value); set(next)
                }
                item.accessibilityIdentifier = id + "." + name
                return item
            })
            menu.accessibilityIdentifier = id
            return menu
        }
        var children: [UIMenuElement] = [
            pick("Show Tasks", "sessions.filter.tasks.showing", symbol: "checklist", current: view.show,
                 options: ProjectTaskShow.allCases.map { ($0.title, $0) }) { $0.show = $1 },
            pick("Sort Tasks", "sessions.filter.tasks.sort", symbol: "arrow.up.arrow.down", current: view.sort,
                 options: ProjectTaskSort.allCases.map { ($0.title, $0) }) { $0.sort = $1 },
            pick("Who", "sessions.filter.tasks.who", symbol: "person.2", current: view.who,
                 options: [("Everyone", nil)] + TodoWho.allCases.map { (ProjectTasks.whoTitle($0), $0) }) { $0.who = $1 },
        ]
        let open = list.map { ProjectTasks.openTasks(in: $0.id, of: store.tasks) } ?? []
        var tags = ProjectTasks.tags(in: open)
        if let tag = view.tag, !tags.contains(ProjectTasks.foldedTag(tag)) { tags.append(ProjectTasks.foldedTag(tag)) }
        if !tags.isEmpty {
            children.append(pick("Tag", "sessions.filter.tasks.tag", symbol: "tag", current: view.tag.map(ProjectTasks.foldedTag),
                                 options: [("Any Tag", nil)] + tags.map { ("#" + $0, $0) }) { $0.tag = $1 })
        }
        if !view.isStandard {
            let reset = UIAction(title: "Reset Tasks View", image: UIImage(systemName: "arrow.counterclockwise")) { _ in set(.standard) }
            reset.accessibilityIdentifier = "sessions.filter.tasks.reset"
            children.append(UIMenu(options: .displayInline, children: [reset]))
        }
        return UIMenu(title: "Tasks", identifier: UIMenu.Identifier("sessions.filter.tasks"), options: .displayInline, children: children)
    }
}
