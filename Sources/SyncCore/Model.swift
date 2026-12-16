import CryptoKit
import Foundation

public struct SyncFailure: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func encoded<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(value)
}

public struct SyncFolder: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var parentID: String?
    public var name: String
    public var protected: Bool
    public var contentStamp: String
    public init(id: String, parentID: String?, name: String, protected: Bool = false, contentStamp: String = "") {
        self.id = id; self.parentID = parentID; self.name = name; self.protected = protected
        self.contentStamp = contentStamp
    }
}

public struct SyncBookmark: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var parentID: String
    public var title: String
    public var url: String
    public var contentStamp: String
    public var supported: Bool
    public init(id: String, parentID: String, title: String, url: String,
                contentStamp: String = "", supported: Bool = true) {
        self.id = id; self.parentID = parentID; self.title = title; self.url = url
        self.contentStamp = contentStamp; self.supported = supported
    }
    public var isWebLink: Bool {
        supported && ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "")
    }
}

public struct Snapshot: Codable, Equatable, Sendable {
    public var rootID: String
    public var folders: [SyncFolder]
    public var bookmarks: [SyncBookmark]
    public var revision: String
    public var outsideFolderIDs: Set<String>
    public var outsideBookmarkIDs: Set<String>
    public init(rootID: String, folders: [SyncFolder], bookmarks: [SyncBookmark], revision: String = "",
                outsideFolderIDs: Set<String> = [], outsideBookmarkIDs: Set<String> = []) {
        self.rootID = rootID; self.folders = folders; self.bookmarks = bookmarks; self.revision = revision
        self.outsideFolderIDs = outsideFolderIDs; self.outsideBookmarkIDs = outsideBookmarkIDs
    }
    public func validated() throws -> Snapshot {
        guard Set(folders.map(\.id)).count == folders.count,
              Set(bookmarks.map(\.id)).count == bookmarks.count,
              let root = folders.first(where: { $0.id == rootID }), root.parentID == nil,
              !root.protected else { throw SyncFailure("The selected root is missing, special, or has ambiguous IDs. Reselect it.") }
        let allIDs = Set(folders.map(\.id))
        for folder in folders where folder.id != rootID {
            var seen = Set([folder.id])
            var parent = folder.parentID
            while let id = parent {
                guard allIDs.contains(id), seen.insert(id).inserted else {
                    throw SyncFailure("The selected folder hierarchy is incomplete or cyclic.")
                }
                parent = folders.first(where: { $0.id == id })?.parentID
            }
            guard seen.contains(rootID) else { throw SyncFailure("A folder is outside the selected root.") }
        }
        guard bookmarks.allSatisfy({ allIDs.contains($0.parentID) }) else {
            throw SyncFailure("The bookmark read is incomplete. No changes were made.")
        }
        return self
    }
    public func subtree(_ id: String) -> Set<String> {
        var found: Set<String> = [id]
        var changed = true
        while changed {
            let old = found.count
            for folder in folders where folder.parentID.map(found.contains) == true { found.insert(folder.id) }
            changed = old != found.count
        }
        return found
    }
}

public struct IDPair: Codable, Equatable, Sendable {
    public var safari: String
    public var linkwarden: String
    public init(safari: String, linkwarden: String) { self.safari = safari; self.linkwarden = linkwarden }
}

public struct Baseline: Codable, Equatable, Sendable {
    public var version = 1
    public var key: String
    public var safari: Snapshot
    public var linkwarden: Snapshot
    public var folderPairs: [IDPair]
    public var bookmarkPairs: [IDPair]
    public var confirmedAt: Date
    public init(key: String, safari: Snapshot, linkwarden: Snapshot,
                folderPairs: [IDPair], bookmarkPairs: [IDPair], confirmedAt: Date = Date()) {
        self.key = key; self.safari = safari; self.linkwarden = linkwarden
        self.folderPairs = folderPairs; self.bookmarkPairs = bookmarkPairs; self.confirmedAt = confirmedAt
    }
}

public enum Side: String, Codable, Sendable { case safari, linkwarden }
public enum ChangeKind: String, Codable, Sendable { case createFolder, createBookmark, deleteFolder, deleteBookmark }

public struct Change: Codable, Equatable, Identifiable, Sendable {
    public var side: Side
    public var kind: ChangeKind
    public var itemID: String
    public var parentID: String?
    public var title: String
    public var url: String?
    public var id: String { "\(side.rawValue):\(kind.rawValue):\(itemID)" }
    public var isDeletion: Bool { kind == .deleteFolder || kind == .deleteBookmark }
    public init(side: Side, kind: ChangeKind, itemID: String, parentID: String? = nil,
                title: String = "", url: String? = nil) {
        self.side = side; self.kind = kind; self.itemID = itemID
        self.parentID = parentID; self.title = title; self.url = url
    }
}

public struct SyncPlan: Sendable {
    public var key: String
    public var safari: Snapshot
    public var linkwarden: Snapshot
    public var changes: [Change]
    public var folderPairs: [IDPair]
    public var bookmarkPairs: [IDPair]
    public var bootstrap: Bool
    public var largeDeletion: Bool
    public var expectedBaseline: Baseline?
    public var needsApproval: Bool { bootstrap || largeDeletion }
    public init(key: String, safari: Snapshot, linkwarden: Snapshot, changes: [Change],
                folderPairs: [IDPair], bookmarkPairs: [IDPair], bootstrap: Bool, largeDeletion: Bool,
                expectedBaseline: Baseline?) {
        self.key = key; self.safari = safari; self.linkwarden = linkwarden; self.changes = changes
        self.folderPairs = folderPairs; self.bookmarkPairs = bookmarkPairs; self.bootstrap = bootstrap
        self.largeDeletion = largeDeletion; self.expectedBaseline = expectedBaseline
    }
}

public struct AppliedIDs: Sendable {
    public var folders: [String: String] = [:]
    public var bookmarks: [String: String] = [:]
    public init() {}
}

public protocol BookmarkAdapter: Sendable {
    func snapshot(rootID: String) async throws -> Snapshot
    func apply(_ changes: [Change], to snapshot: Snapshot) async throws -> AppliedIDs
}

public struct FolderChoice: Identifiable, Equatable, Sendable {
    public let id: String
    public let path: String
    public init(id: String, path: String) { self.id = id; self.path = path }
}

func folderChoices(_ folders: [SyncFolder]) -> [FolderChoice] {
    let byID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
    return folders.filter { !$0.protected }.map { folder in
        var parts = [folder.name]
        var parent = folder.parentID
        var seen = Set([folder.id])
        while let id = parent, let ancestor = byID[id], seen.insert(id).inserted {
            parts.insert(ancestor.name, at: 0); parent = ancestor.parentID
        }
        return FolderChoice(id: folder.id, path: parts.joined(separator: " / "))
    }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
}
