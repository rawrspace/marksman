import Darwin
import Foundation

public actor StateStore {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }
    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SafariLinkwardenSync", isDirectory: true)
    }
    public static func key(server: String, account: String, safari: String, linkwarden: String) -> String {
        digest(Data([server, account, safari, linkwarden].joined(separator: "\n").utf8))
    }
    public func load(key: String) throws -> Baseline? {
        let url = directory.appendingPathComponent("state-\(digest(Data(key.utf8))).json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        guard let value = try? JSONDecoder().decode(Baseline.self, from: data),
              value.version == 1, value.key == key,
              (try? value.safari.validated()) != nil, (try? value.linkwarden.validated()) != nil else { return nil }
        for (pairs, localIDs, remoteIDs) in [
            (value.folderPairs, Set(value.safari.folders.map(\.id)), Set(value.linkwarden.folders.map(\.id))),
            (value.bookmarkPairs, Set(value.safari.bookmarks.map(\.id)), Set(value.linkwarden.bookmarks.map(\.id))),
        ] {
            guard Set(pairs.map(\.safari)).count == pairs.count,
                  Set(pairs.map(\.linkwarden)).count == pairs.count,
                  pairs.allSatisfy({ localIDs.contains($0.safari) && remoteIDs.contains($0.linkwarden) }) else { return nil }
        }
        guard value.folderPairs.contains(IDPair(safari: value.safari.rootID, linkwarden: value.linkwarden.rootID)) else { return nil }
        return value
    }
    public func save(_ value: Baseline) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent("state-\(digest(Data(value.key.utf8))).json")
        try encoded(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func prepareForWrite() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let probe = directory.appendingPathComponent(".state-write-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: probe) }
        try Data().write(to: probe, options: .withoutOverwriting)
        try FileManager.default.removeItem(at: probe)
    }
}

private final class RunLock {
    private let descriptor: Int32
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        descriptor = open(directory.appendingPathComponent("sync.lock").path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw SyncFailure("Cannot open the local sync lock.") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw SyncFailure("Another sync is running. Try again after it completes.")
        }
    }
    func release() { flock(descriptor, LOCK_UN); close(descriptor) }
}

public actor SyncSession {
    private let safari: any BookmarkAdapter
    private let remote: any BookmarkAdapter
    private let state: StateStore
    private var running = false
    public init(safari: any BookmarkAdapter, remote: any BookmarkAdapter, state: StateStore) {
        self.safari = safari; self.remote = remote; self.state = state
    }
    public func preview(key: String, safariRoot: String, remoteRoot: String) async throws -> SyncPlan {
        async let local = safari.snapshot(rootID: safariRoot)
        async let server = remote.snapshot(rootID: remoteRoot)
        let baseline = try await state.load(key: key)
        return try await SyncPlanner.plan(key: key, safari: local, linkwarden: server, baseline: baseline)
    }
    public func execute(_ plan: SyncPlan, approved: Bool) async throws -> Baseline {
        guard !running else { throw SyncFailure("A sync is already running.") }
        guard approved || !plan.needsApproval else { throw SyncFailure("Review and approve this preview before changes are made.") }
        running = true
        defer { running = false }
        let lock = try RunLock(directory: state.directory)
        defer { lock.release() }
        try await state.prepareForWrite()
        guard try await state.load(key: plan.key) == plan.expectedBaseline else {
            throw SyncFailure("Sync history changed since this preview. Generate a fresh preview.")
        }
        async let currentLocal = safari.snapshot(rootID: plan.safari.rootID)
        async let currentRemote = remote.snapshot(rootID: plan.linkwarden.rootID)
        guard try await currentLocal == plan.safari, try await currentRemote == plan.linkwarden else {
            throw SyncFailure("Bookmarks changed since the preview. Generate a fresh preview.")
        }
        let remoteIDs = try await remote.apply(plan.changes.filter { $0.side == .linkwarden }, to: plan.linkwarden)
        let localIDs = try await safari.apply(plan.changes.filter { $0.side == .safari }, to: plan.safari)
        async let finalLocal = safari.snapshot(rootID: plan.safari.rootID)
        async let finalRemote = remote.snapshot(rootID: plan.linkwarden.rootID)
        let local = try await finalLocal
        let server = try await finalRemote
        for change in plan.changes where change.isDeletion {
            let current = change.side == .safari ? local : server
            let retained = change.kind == .deleteFolder
                ? current.folders.contains { $0.id == change.itemID }
                : current.bookmarks.contains { $0.id == change.itemID }
            guard !retained else { throw SyncFailure("A deletion was not retained. History was not advanced; preview again.") }
        }
        let folderPairs = plan.folderPairs.map {
            IDPair(safari: localIDs.folders[$0.safari] ?? $0.safari,
                   linkwarden: remoteIDs.folders[$0.linkwarden] ?? $0.linkwarden)
        }
        let bookmarkPairs = plan.bookmarkPairs.map {
            IDPair(safari: localIDs.bookmarks[$0.safari] ?? $0.safari,
                   linkwarden: remoteIDs.bookmarks[$0.linkwarden] ?? $0.linkwarden)
        }
        guard folderPairs.allSatisfy({ pair in
            local.folders.contains { $0.id == pair.safari } && server.folders.contains { $0.id == pair.linkwarden }
        }), bookmarkPairs.allSatisfy({ pair in
            local.bookmarks.contains { $0.id == pair.safari } && server.bookmarks.contains { $0.id == pair.linkwarden }
        }) else { throw SyncFailure("Changes could not be confirmed. Sync history was not advanced; preview again.") }
        let value = Baseline(key: plan.key, safari: local, linkwarden: server,
                             folderPairs: folderPairs, bookmarkPairs: bookmarkPairs)
        try await state.save(value)
        return value
    }
}
