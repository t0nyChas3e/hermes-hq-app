import Foundation
import Testing
@testable import HermesHQNative

// [tasks-projects] Owner 2026-12-12: "one home per project". Working tasks from the project page: the ＋'s list, Work on It's
// bot, the folder a task chat starts in, what the Task Page and the row say, and that a hidden task chat in the project's
// folder stays out of every list, count and mute (HermesKit/Model/ProjectTaskRules.swift).
@Suite(.serialized) struct ProjectTasksWorkTests {
    private let root = "/Users/me/Projects/demo"

    private func list(_ id: String, _ name: String, key: String? = nil, bot: String? = nil) -> TodoUserSection {
        TodoUserSection(id: id, name: name, bot: bot, project: key.map { TodoProjectLink(key: $0, label: name) })
    }

    private func task(_ id: String = "t1", helper: String? = nil, who: String = "me", section: String? = "demo") -> TodoTask {
        TodoTask(id: id, title: id, who: who, bot: helper, status: "open", section: section, position: 0)
    }

    // MARK: ＋ New Task

    @Test func theLinkedListIsUsedWithoutAsking() {
        let sections = [list("a", "Other"), list("b", "Demo", key: root)]
        #expect(ProjectTasks.addPlan(key: root, label: "Demo", in: sections) == .use(sections[1]))
    }

    @Test func aListOfTheProjectsFoldedNameIsOffered() {
        let sections = [list("a", "Chores"), list("b", " demo ")]
        #expect(ProjectTasks.addPlan(key: root, label: "Demo", in: sections) == .ask(sections[1]))
        let accented = [list("c", "Cafe")]
        #expect(ProjectTasks.addPlan(key: "/Users/me/Projects/cafe", label: "Café", in: accented) == .ask(accented[0]))
    }

    @Test func aSameNameListOnAnotherProjectIsNotOfferedAndNoListMakesOne() {
        let taken = [list("b", "Demo", key: "/Users/me/Projects/other")]
        #expect(ProjectTasks.addPlan(key: root, label: "Demo", in: taken) == .make)
        #expect(ProjectTasks.addPlan(key: root, label: "Demo", in: []) == .make)
        // Names that only look alike are not offered (exact, folded).
        #expect(ProjectTasks.addPlan(key: root, label: "Demo", in: [list("c", "Demo 2")]) == .make)
        #expect(ProjectTasks.addPlan(key: root, label: "", in: [list("c", "")]) == .make)
    }

    @Test func theNewListIsNamedAfterTheProjectWithItsIconAndColour() {
        let look = ProjectLook(symbol: "hammer", color: 7)
        let made = ProjectTasks.newList(id: "x", label: " Demo ", look: look, in: [])
        #expect(made.name == "Demo" && made.id == "x")
        #expect(made.icon == "hammer")
        #expect(made.color == ProjectTasks.listLook(of: look).color?.rawValue)
        // A project with no colour or symbol: the list's own next colour, and the list's own icon.
        let plain = ProjectTasks.newList(id: "y", label: String(repeating: "A", count: 80), look: ProjectLook(), in: [])
        #expect(plain.name.count == 60 && plain.icon == nil)
        #expect(plain.color == TodoLists.nextColor([]).rawValue)
        // Linking it clears whoever held the project before, in the same write.
        let held = [list("old", "Old", key: root)]
        let next = ProjectTasks.linking(made.id, to: TodoProjectLink(key: root, label: "Demo"), in: held + [made])
        #expect(next.first { $0.id == "old" }?.project == nil && next.first { $0.id == "x" }?.project?.key == root)
    }

    // MARK: Work on It

    @Test func theBotIsTheTasksThenTheListsThenTheProjectsThenAsk() {
        let bots = ["default", "otto", "ivy", "wren"]
        let mine = task(helper: "wren", who: "bot")
        let plain = task()
        let owned = list("demo", "Demo", key: root, bot: "ivy")
        #expect(ProjectTasks.workBot(task: mine, list: owned, projectBot: "otto", bots: bots) == .bot("wren"))
        #expect(ProjectTasks.workBot(task: plain, list: owned, projectBot: "otto", bots: bots) == .bot("ivy"))
        #expect(ProjectTasks.workBot(task: plain, list: list("demo", "Demo", key: root), projectBot: "otto", bots: bots) == .bot("otto"))
        #expect(ProjectTasks.workBot(task: plain, list: nil, projectBot: nil, bots: bots) == .ask)
    }

    @Test func aBotThatIsGoneOrAskIsSkipped() {
        let bots = ["default", "otto"]
        let gone = task(helper: "juno", who: "bot")
        #expect(ProjectTasks.workBot(task: gone, list: list("demo", "Demo", bot: "herald"), projectBot: "otto", bots: bots) == .bot("otto"))
        #expect(ProjectTasks.workBot(task: gone, list: nil, projectBot: ProjectDefaultBot.ask, bots: bots) == .ask)
        #expect(ProjectTasks.workBot(task: task(helper: ""), list: nil, projectBot: "", bots: bots) == .ask)
    }

    @Test func theProjectsDefaultBotComesFromItsSettings() {
        #expect(ProjectDefaultBot.resolve(stored: "ivy", own: ["otto"], bots: ["otto", "ivy"]) == "ivy")
        #expect(ProjectDefaultBot.resolve(stored: ProjectDefaultBot.ask, own: ["otto"], bots: ["otto"]) == nil)
        #expect(ProjectDefaultBot.resolve(stored: nil, own: ["otto"], bots: ["otto", "ivy"]) == "otto")
        #expect(ProjectDefaultBot.resolve(stored: nil, own: ["otto", "ivy"], bots: ["otto", "ivy"]) == nil)
    }

    @Test func aTaskTheBotAlreadyHasIsOnlyOpened() {
        #expect(ProjectTasks.needsAssign(task(), to: "otto"))
        #expect(ProjectTasks.needsAssign(task(helper: "ivy", who: "bot"), to: "otto"))
        #expect(!ProjectTasks.needsAssign(task(helper: "otto", who: "bot"), to: "otto"))
        #expect(!ProjectTasks.needsAssign(task(helper: "otto", who: "together"), to: "otto"))
    }

    // MARK: The folder

    @Test func aTaskChatOfALinkedListStartsInTheProjectsRoot() {
        let entries = [SessionProjectEntry(key: root, label: "Demo")]
        let sections = [list("demo", "Demo", key: root + "/"), list("misc", "Misc")]
        #expect(ProjectTasks.chatFolder(for: task(section: "demo"), in: sections, among: entries) == root)
        #expect(ProjectTasks.chatFolder(for: task(section: "misc"), in: sections, among: entries) == nil, "a list on no project")
        #expect(ProjectTasks.chatFolder(for: task(section: nil), in: sections, among: entries) == nil, "a task in no list")
        #expect(ProjectTasks.chatFolder(for: task(section: "gone"), in: sections, among: entries) == nil)
    }

    @Test func aDanglingLinkOrAProjectWithNoFolderStartsAsBefore() {
        let sections = [list("demo", "Demo", key: "/Users/me/Moved/demo")]
        #expect(ProjectTasks.chatFolder(for: task(), in: sections, among: [SessionProjectEntry(key: root, label: "Demo")]) == nil)
        let bare = [list("demo", "Demo", key: "id:otto/p1")]
        #expect(ProjectTasks.chatFolder(for: task(), in: bare, among: [SessionProjectEntry(key: "id:otto/p1", label: "Demo")]) == nil)
    }

    @Test func aLinkInsideAProjectsFolderStartsInTheProjectsRoot() {
        let sections = [list("demo", "Demo", key: root + "/app")]
        let entries = [SessionProjectEntry(key: root, label: "Demo")]
        #expect(ProjectTasks.chatFolder(for: task(), in: sections, among: entries, pathsByKey: [root: [root]]) == root)
    }

    @Test func theTaskPageSaysWhereItWorksOnlyWhenTrue() {
        #expect(ProjectTasks.worksInWords(startedIn: root, hasChat: true) == "works in ~/Projects/demo")
        #expect(ProjectTasks.worksInWords(startedIn: root, hasChat: false) == nil, "no chat yet")
        #expect(ProjectTasks.worksInWords(startedIn: nil, hasChat: true) == nil, "an older chat")
        #expect(ProjectTasks.worksInWords(startedIn: "  ", hasChat: true) == nil)
        #expect(ProjectTasks.folderWords("/home/me/code/demo/") == "~/code/demo")
        #expect(ProjectTasks.folderWords("/srv/demo") == "/srv/demo")
        #expect(ProjectTasks.folderWords("/Users/me") == "~")
    }

    @MainActor @Test func theFolderAChatStartedInIsKeptPerTask() {
        let account = GatewayAccount.botsTestAccount
        let id = "folder-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "tasks.chatFolders.\(account.id)") }
        #expect(ProjectTaskLinks.startedIn(task: id, account: account) == nil)
        ProjectTaskLinks.rememberFolder(nil, task: id, account: account)
        #expect(ProjectTaskLinks.startedIn(task: id, account: account) == nil, "a folderless chat is not recorded")
        ProjectTaskLinks.rememberFolder(root, task: id, account: account)
        #expect(ProjectTaskLinks.startedIn(task: id, account: account) == root)
        #expect(ProjectTaskLinks.startedIn(task: "other", account: account) == nil)
    }

    // MARK: The row's pull request

    @Test func aRowDrawsOnlyAKnownPullRequest() {
        #expect(ProjectTasks.prMark(nil) == nil)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .open)) == .open)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .draft)) == .draft)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .merged)) == .merged)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .none)) == nil)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .unknown, unknownReason: .checking)) == nil)
        #expect(ProjectTasks.prMark(SessionPRStatus(state: .unknown, unknownReason: .unmatched)) == nil)
    }

    @Test func aRowsPullRequestChangesItsSign() {
        let base = TodoRowModel(id: "t1", title: "t1", line: TodoRowLine(lead: nil, tone: .plain, rest: []), done: false)
        var withPR = base
        withPR.prState = .open
        #expect(base != withPR && base.hashValue != withPR.hashValue)
    }

    // MARK: Hidden task chats in the project's folder

    nonisolated private static func srow(_ id: String, hidden: Bool, cwd: String, unread: Bool = false, active: Bool = false) -> JSONValue {
        [
            "id": .string(id), "profile": "otto", "title": .string(hidden ? "Task: Fix it · \(id)" : "Chat \(id)"), "preview": "hi",
            "last_active": 1_791_000_000, "started_at": 1_790_999_940, "message_count": 2, "source": "desktop",
            "pinned": false, "unread": .bool(unread), "hidden": .bool(hidden), "is_active": .bool(active), "cwd": .string(cwd),
        ]
    }

    @Test func aHiddenTaskChatInTheProjectsFolderIsInNoListCountOrMute() async throws {
        let rows: [JSONValue] = [
            Self.srow("c1", hidden: false, cwd: root),
            Self.srow("task1", hidden: true, cwd: root, unread: true, active: true),
            Self.srow("task2", hidden: true, cwd: root + "/app", unread: true),
        ]
        let client = BotsFakeGatewayClient()
        client.onREST { _, _, _, _ in
            try! JSONValue.object(["recents": ["sessions": .array(rows)], "cron": ["sessions": []], "messaging": ["sessions": []]]).encoded()
        }
        let store = SessionStore(client: client, account: .botsTestAccount, cacheDirectory: BotsTest.tempDirectory(), timing: .fast)
        defer { store.stop() }
        #expect(await BotsTest.waitUntil { store.loadState == .ready })
        store.projectsByProfile = ["otto": [SessionProject(id: "demo", label: "Demo", root: root, paths: [root])]]
        store.setProjectNotify(root, .mute)

        // The lists and the desktop sidebar read these rows.
        #expect(store.sessions.map(\.id) == ["c1"])
        // The project's page: its chats, its counts.
        store.setView { $0.groupBy = .project; $0.projectFilter = [root] }
        let groups = store.listGroups()
        #expect(groups.flatMap(\.sessions).map(\.id) == ["c1"])
        let page = try #require(groups.first { $0.pageKey == root })
        #expect(page.total == 1 && page.needs == 0 && page.ready == 0 && page.busy == 0, "the unread, running task chats are not counted")
        // The project's mute names the chats a list shows: a task chat is not among them, so it is not muted.
        let muted = store.projectMuteLevels
        #expect(muted["c1"] == .mute && muted["task1"] == nil && muted["task2"] == nil)
        #expect(ProjectMutes.allows(kind: "message.complete", account: "acct", session: "task1", levels: ["acct": muted]))
        #expect(!ProjectMutes.allows(kind: "message.complete", account: "acct", session: "c1", levels: ["acct": muted]))
    }
}
