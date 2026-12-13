// [tasks-projects] Owner 2026-12-12: "one home per project". Task chats of a linked list start in the project's root
// folder (still hidden: no list, count or sidebar shows them, and the project's mute doesn't reach them: it names the
// chats a list shows). The folder a task's chat started in is kept on this device, so the Task Page says "works in
// <folder>" only for a chat that did; older task chats, and ones made on another device, say nothing.

import Foundation

@MainActor
extension ProjectTaskLinks {
    private static func foldersKey(_ account: GatewayAccount) -> String { "tasks.chatFolders.\(account.id)" }

    /// Where a new chat for `task` starts: the project's folder when its list is linked to a project that is still there.
    static func chatFolder(for task: TodoTask, store: TasksStore) -> String? {
        guard store.projectLinksSupported else { return nil }
        return ProjectTasks.chatFolder(for: task, in: store.sections, among: entries(), pathsByKey: pathsByKey())
    }

    /// The chat the gateway just made for `task` started in `folder` (nothing is kept for a folderless one).
    static func rememberFolder(_ folder: String?, task: String, account: GatewayAccount) {
        guard let folder, !folder.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: foldersKey(account)) as? [String: String] ?? [:]
        all[task] = folder
        UserDefaults.standard.set(all, forKey: foldersKey(account))
    }

    /// The folder the task's chat started in, if this device made it there.
    static func startedIn(task: String, account: GatewayAccount) -> String? {
        (UserDefaults.standard.dictionary(forKey: foldersKey(account)) as? [String: String])?[task]
    }

    /// The Task Page's "works in ~/Projects/demo": only for a chat that started in a folder.
    static func worksIn(_ task: TodoTask, account: GatewayAccount) -> String? {
        ProjectTasks.worksInWords(startedIn: startedIn(task: task.id, account: account),
                                  hasChat: TaskChatLinks.link(task, account: account) != nil)
    }
}
