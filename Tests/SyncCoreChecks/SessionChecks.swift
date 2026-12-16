import Foundation
import SyncCore

actor MemoryAdapter: BookmarkAdapter {
    var value: Snapshot
    var failWrites = false
    var ignoreDeletes = false
    init(_ value: Snapshot) { self.value = value }
    func snapshot(rootID: String) throws -> Snapshot { try value.validated() }
    func set(_ value: Snapshot) { self.value = value }
    func setFailWrites() { failWrites = true }
    func allowWrites() { failWrites = false }
    func setIgnoreDeletes() { ignoreDeletes = true }
    func apply(_ changes: [Change], to snapshot: Snapshot) throws -> AppliedIDs {
        guard !changes.isEmpty else { return AppliedIDs() }
        if failWrites && !changes.isEmpty { throw SyncFailure("Simulated write failure.") }
        guard value == snapshot else { throw SyncFailure("Stale memory snapshot.") }
        var result = AppliedIDs()
        for change in changes {
            switch change.kind {
            case .createFolder:
                let id = UUID().uuidString
                value.folders.append(SyncFolder(id: id, parentID: change.parentID.map { result.folders[$0] ?? $0 }, name: change.title))
                result.folders[change.itemID] = id
            case .createBookmark:
                let id = UUID().uuidString
                value.bookmarks.append(SyncBookmark(id: id, parentID: result.folders[change.parentID!] ?? change.parentID!,
                                                    title: change.title, url: change.url!))
                result.bookmarks[change.itemID] = id
            case .deleteBookmark:
                if !ignoreDeletes { value.bookmarks.removeAll { $0.id == change.itemID } }
            case .deleteFolder:
                let tree = value.subtree(change.itemID)
                value.folders.removeAll { tree.contains($0.id) }
                value.bookmarks.removeAll { tree.contains($0.parentID) }
            }
        }
        value.revision = UUID().uuidString
        return result
    }
}

@MainActor
final class SessionChecks {
    func snapshot(_ root: String, links: [SyncBookmark] = []) -> Snapshot {
        Snapshot(rootID: root, folders: [SyncFolder(id: root, parentID: nil, name: root)], bookmarks: links)
    }
    func directory() throws -> URL { try AdapterChecks().directory() }
    func persistence() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = MemoryAdapter(snapshot("L", links: [SyncBookmark(id: "a", parentID: "L", title: "A", url: "https://a.example")]))
        let remote = MemoryAdapter(snapshot("R"))
        let store = StateStore(directory: dir)
        let first = SyncSession(safari: local, remote: remote, state: store)
        let plan = try await first.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        let saved = try await first.execute(plan, approved: true)
        expectEqual(saved.bookmarkPairs.count, 1)
        let reloaded = try await StateStore(directory: dir).load(key: "pair")
        expectEqual(reloaded, saved)
        var removed = await local.value
        removed.bookmarks = []; removed.revision = "deleted"
        await local.set(removed)
        let restarted = SyncSession(safari: local, remote: remote, state: StateStore(directory: dir))
        let deletion = try await restarted.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        expectEqual(deletion.changes.map(\.kind), [.deleteBookmark])
        _ = try await restarted.execute(deletion, approved: true)
        expect(await remote.value.bookmarks.isEmpty)
    }
    func recovery() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = MemoryAdapter(snapshot("L")), remote = MemoryAdapter(snapshot("R"))
        let store = StateStore(directory: dir)
        let session = SyncSession(safari: local, remote: remote, state: store)
        let plan = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        expect(plan.bootstrap)
        await expectAsyncThrows { try await session.execute(plan, approved: false) }
        let value = Baseline(key: "pair", safari: snapshot("L"), linkwarden: snapshot("R"),
                             folderPairs: [IDPair(safari: "L", linkwarden: "R")], bookmarkPairs: [])
        try await store.save(value)
        let stateFile = dir.appendingPathComponent("state-\(digest(Data("pair".utf8))).json")
        try Data("damaged".utf8).write(to: stateFile)
        expect(try await store.load(key: "pair") == nil)
        expect(try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R").bootstrap)
    }
    func partialFailure() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = MemoryAdapter(snapshot("L", links: [SyncBookmark(id: "a", parentID: "L", title: "A", url: "https://a.example")]))
        let remote = MemoryAdapter(snapshot("R"))
        await remote.setFailWrites()
        let store = StateStore(directory: dir)
        let session = SyncSession(safari: local, remote: remote, state: store)
        let plan = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        await expectAsyncThrows { try await session.execute(plan, approved: true) }
        expect(try await store.load(key: "pair") == nil)
    }
    func recoverPartialRun() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = MemoryAdapter(snapshot("L", links: [SyncBookmark(id: "a", parentID: "L", title: "A", url: "https://a.example")]))
        let remote = MemoryAdapter(snapshot("R", links: [SyncBookmark(id: "b", parentID: "R", title: "B", url: "https://b.example")]))
        await local.setFailWrites()
        let store = StateStore(directory: dir)
        let session = SyncSession(safari: local, remote: remote, state: store)
        let initial = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        await expectAsyncThrows { try await session.execute(initial, approved: true) }
        expectEqual(await remote.value.bookmarks.count, 2)
        expect(try await store.load(key: "pair") == nil)
        await local.allowWrites()
        let retry = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        expectEqual(retry.changes.count, 1)
        let saved = try await session.execute(retry, approved: true)
        expectEqual(saved.bookmarkPairs.count, 2)
        expectEqual(await remote.value.bookmarks.count, 2)
        expectEqual(await local.value.bookmarks.count, 2)
    }
    func stalePreviewAndUnconfirmedDelete() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = MemoryAdapter(snapshot("L", links: [SyncBookmark(id: "a", parentID: "L", title: "A", url: "https://a.example")]))
        let remote = MemoryAdapter(snapshot("R"))
        let store = StateStore(directory: dir)
        let session = SyncSession(safari: local, remote: remote, state: store)
        let initial = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        var edited = await local.value
        edited.bookmarks[0].title = "Changed after preview"
        await local.set(edited)
        await expectAsyncThrows { try await session.execute(initial, approved: true) }
        expect(await remote.value.bookmarks.isEmpty)
        let fresh = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        let saved = try await session.execute(fresh, approved: true)
        var deleted = await local.value
        deleted.bookmarks = []; deleted.revision = "deleted"
        await local.set(deleted)
        await remote.setIgnoreDeletes()
        let removal = try await session.preview(key: "pair", safariRoot: "L", remoteRoot: "R")
        await expectAsyncThrows { try await session.execute(removal, approved: true) }
        expectEqual(try await store.load(key: "pair"), saved)
    }
}
