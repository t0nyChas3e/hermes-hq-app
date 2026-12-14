import Foundation
import Synchronization
import Testing
@testable import HermesHQNative

// [tasks-projects] Owner 2026-12-13: "linking … works for real". Linking a task list to a project, end to end through
// TasksStore, against the JSON the add-on's own routes answered (Tests/Fixtures/tasks-project-link.json: captured from
// hermes-hq-push 0.9.104 through its FastAPI routes with demo data). The first build of this feature passed every unit
// test and still never stuck on a real gateway, because the add-on's route model dropped `project` (0.9.103).
nonisolated enum LinkFixture { static let json: JSONValue = { try! BotsFixture.json("tasks-project-link") }() }

/// The add-on as the fixture recorded it: lists, then the one task, then the link taken off.
nonisolated final class LinkGateway: Sendable {
    let state = Mutex<(linked: Bool, made: Bool, unlinked: Bool)>((false, false, false))
    let fixture = LinkFixture.json

    func answer(_ request: PagesFakeClient.Request) throws -> JSONValue {
        switch (request.method, request.path) {
        case ("PUT", let path) where path.hasSuffix("/sections"):
            let clears = request.body?["sections"]?.array?.first?["project"] == JSONValue.null
            state.withLock { if clears { $0.unlinked = true; $0.linked = false } else { $0.linked = true } }
            return clears ? fixture["unlinkAnswer"]! : fixture["putAnswer"]!
        case ("POST", let path) where path.hasSuffix("/tasks"):
            state.withLock { $0.made = true }
            return fixture["createAnswer"]!
        case ("GET", _):
            let now = state.withLock { $0 }
            if now.unlinked { return fixture["unlinked"]! }
            return now.linked ? fixture["linked"]! : fixture["empty"]!
        default:
            return .object([:])
        }
    }
}


@MainActor
@Suite(.serialized) struct ProjectTaskLinkRoundTripTests {
    private static let root = "/Users/me/Projects/demo"
    private static var fixture: JSONValue { LinkFixture.json }

    private func part(_ name: String) -> JSONValue { Self.fixture[name] ?? .null }

    private func store(_ gateway: LinkGateway) -> (TasksStore, PagesFakeClient) {
        let client = PagesFakeClient { try gateway.answer($0) }
        return (TasksStore(api: TasksAPI(client: client), account: client.account, directory: nil), client)
    }

    // MARK: Shapes

    @Test func theAddOnsAnswersDecodeWithTheProject() throws {
        let linked = try JSONDecoder().decode(TodoListAnswer.self, from: part("linked").encoded())
        #expect(linked.projectLinks && linked.lists)
        let list = try #require(linked.sections?.first)
        #expect(list.project == TodoProjectLink(key: Self.root, label: "Demo"))
        #expect(linked.tasks?.first?.section == list.id)
        let gone = try JSONDecoder().decode(TodoListAnswer.self, from: part("unlinked").encoded())
        #expect(gone.sections?.first?.project == nil)
    }

    @Test func theAppsWriteIsTheShapeTheRouteTakes() async throws {
        let (store, client) = store(LinkGateway())
        await store.refresh()
        let draft = TodoUserSection(id: TodoIDs.local(), name: "Demo", color: "blue", icon: "hammer")
        let next = ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: [draft])
        _ = await store.saveSections(next)
        let put = try #require(client.log.first { $0.method == "PUT" })
        #expect(put.body == part("putRequest"))
    }

    // MARK: End to end

    @Test func linkTaskThenReadBackKeepsTheProjectAndItsTasks() async throws {
        let gateway = LinkGateway()
        let (store, _) = store(gateway)
        await store.refresh()
        #expect(store.projectLinksSupported && store.sections.isEmpty)

        // ＋ New Task on a project with no list: the list is made, linked, and the task filed in it.
        let draft = ProjectTasks.newList(id: TodoIDs.local(), label: "Demo", look: ProjectLook(symbol: "hammer", color: 7), in: [])
        let next = ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: [draft])
        let saved = try #require(await store.saveSections(next))
        let list = try #require(ProjectTasks.list(forProject: Self.root, in: saved))
        #expect(list.id == "1da143f8f4a147a7b8731bfc29248dd6")
        let made = await store.add(["title": .string("Write the intro"), "who": .string("me"), "section": .string(list.id)])
        #expect(made?.section == list.id)

        // Every read after that — the forced one the save kicks off, a poll, a fresh store from disk — still has both.
        for _ in 0..<3 {
            await store.refresh(force: true)
            let held = try #require(ProjectTasks.list(forProject: Self.root, in: store.sections))
            #expect(ProjectTasks.openTasks(in: held.id, of: store.tasks).map(\.title) == ["Write the intro"])
        }
        #expect(store.projectLinksSupported)
    }

    @Test func newTaskOnAProjectWithNoListMakesItLinkedAndAsksNothing() async throws {
        // L4: ＋ New Task on a project with no list → .make (no question), the list is named after the project and linked in the
        // same write, the task is filed in it; the second ＋ then just uses it.
        let (store, client) = store(LinkGateway())
        await store.refresh()
        #expect(ProjectTasks.addPlan(key: Self.root, label: "Demo", in: store.sections) == .make)
        let draft = ProjectTasks.newList(id: TodoIDs.local(), label: "Demo", look: ProjectLook(), in: store.sections)
        let saved = try #require(await store.saveSections(ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: store.sections + [draft])))
        let list = try #require(ProjectTasks.list(forProject: Self.root, in: saved))
        #expect(list.name == "Demo")
        let made = await store.add(["title": .string("Write the intro"), "who": .string("me"), "section": .string(list.id)])
        #expect(made?.section == list.id)
        #expect(client.log.filter { $0.method == "PUT" }.count == 1)   // one write made and linked it
        #expect(ProjectTasks.addPlan(key: Self.root, label: "Demo", in: store.sections) == .use(list))
        // A same-name list nobody holds is asked about instead of a second one being made.
        let same = [TodoUserSection(id: "x", name: "demo")]
        #expect(ProjectTasks.addPlan(key: Self.root, label: "Demo", in: same) == .ask(same[0]))
    }

    @Test func aSlowReadThatLeftBeforeTheTaskWasAddedNeverTakesItBack() async throws {
        // L5: a read that left before the add landed answers after it: the block must not lose the list or the task.
        let gateway = LinkGateway()
        let slow = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let held = Mutex(false)
        let client = PagesFakeClient { request in
            if request.method == "GET", held.withLock({ $0 }) {
                held.withLock { $0 = false }
                await withCheckedContinuation { c in slow.withLock { $0 = c } }
                return LinkFixture.json["empty"]!   // as it was when this read left
            }
            return try gateway.answer(request)
        }
        let store = TasksStore(api: TasksAPI(client: client), account: client.account, directory: nil)
        await store.refresh()
        let draft = TodoUserSection(id: TodoIDs.local(), name: "Demo", color: "blue", icon: "hammer")
        let next = ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: [draft])
        held.withLock { $0 = true }
        let stale = Task { await store.refresh(force: true) }          // leaves now, answers late
        #expect(await waitUntil { slow.withLock { $0 != nil } })
        let saved = try #require(await store.saveSections(next))
        let list = try #require(saved.first)
        _ = await store.add(["title": .string("Write the intro"), "who": .string("me"), "section": .string(list.id)])
        slow.withLock { $0?.resume(); $0 = nil }
        await stale.value
        await store.refresh(force: true)
        let now = try #require(ProjectTasks.list(forProject: Self.root, in: store.sections))
        #expect(ProjectTasks.openTasks(in: now.id, of: store.tasks).count == 1)
    }

    @Test func aReadThatLeftBeforeTheAddLandedNeverTakesTheNewTaskBack() async throws {
        // L5, the app's half: the list is read (a poll, a push), the task is added while that read is out, and the read
        // answers as it was. Nothing newer replaces it, so the task used to be dropped until the next read.
        let gateway = LinkGateway()
        let slow = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let held = Mutex(false)
        let client = PagesFakeClient { request in
            if request.method == "GET", held.withLock({ $0 }) {
                held.withLock { $0 = false }
                let before = gateway.state.withLock { $0.made }
                await withCheckedContinuation { c in slow.withLock { $0 = c } }
                return before ? LinkFixture.json["linked"]! : LinkFixture.json["linkedWithoutTask"]!
            }
            return try gateway.answer(request)
        }
        let store = TasksStore(api: TasksAPI(client: client), account: client.account, directory: nil)
        let draft = TodoUserSection(id: TodoIDs.local(), name: "Demo", color: "blue", icon: "hammer")
        await store.refresh()
        let saved = try #require(await store.saveSections(ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: [draft])))
        await store.refresh(force: true)
        held.withLock { $0 = true }
        let stale = Task { await store.refresh(force: true) }
        #expect(await waitUntil { slow.withLock { $0 != nil } })
        _ = await store.add(["title": .string("Write the intro"), "who": .string("me"), "section": .string(saved[0].id)])
        slow.withLock { $0?.resume(); $0 = nil }
        await stale.value
        let list = try #require(ProjectTasks.list(forProject: Self.root, in: store.sections))
        #expect(ProjectTasks.openTasks(in: list.id, of: store.tasks).map(\.title) == ["Write the intro"])
    }

    @Test func unlinkingClearsTheProjectOnBothSides() async throws {
        let gateway = LinkGateway()
        let (store, client) = store(gateway)
        await store.refresh()
        let draft = TodoUserSection(id: TodoIDs.local(), name: "Demo", color: "blue", icon: "hammer")
        let saved = try #require(await store.saveSections(ProjectTasks.linking(draft.id, to: TodoProjectLink(key: Self.root, label: "Demo"), in: [draft])))
        #expect(await ProjectTaskLinks.link(saved[0].id, to: nil, in: store))
        let put = try #require(client.log.last { $0.method == "PUT" })
        #expect(put.body == part("unlinkRequest"))   // `project: null`, as the route clears it
        await store.refresh(force: true)
        #expect(store.sections.first?.project == nil)
        #expect(ProjectTasks.list(forProject: Self.root, in: store.sections) == nil)
    }
}
