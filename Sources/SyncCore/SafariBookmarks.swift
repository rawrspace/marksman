import Foundation

public actor SafariBookmarks: BookmarkAdapter {
    private typealias Node = [String: Any]
    private let file: URL
    private let backups: URL
    private let requireRunning: Bool
    public init(file: URL? = nil, backupDirectory: URL? = nil, requireRunning: Bool = true) {
        self.file = file ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari/Bookmarks.plist")
        self.backups = backupDirectory ?? StateStore.defaultDirectory.appendingPathComponent("backups")
        self.requireRunning = requireRunning
    }
    private func read() throws -> (Data, Node) {
        do {
            let data = try Data(contentsOf: file)
            guard let root = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? Node else {
                throw SyncFailure("Safari's bookmark plist is not a dictionary.")
            }
            return (data, root)
        } catch let error as SyncFailure { throw error }
        catch { throw SyncFailure("Cannot read Safari bookmarks. Grant this app Full Disk Access in System Settings, then quit and reopen the app.") }
    }
    private func flatten(_ root: Node, parent: String?, folders: inout [SyncFolder], links: inout [SyncBookmark]) throws {
        guard let id = root["WebBookmarkUUID"] as? String else { throw SyncFailure("A Safari record has no UUID. No changes were made.") }
        if root["WebBookmarkType"] as? String == "WebBookmarkTypeList" {
            let title = root["Title"] as? String ?? ""
            let special = title == "com.apple.ReadingList" || root["ShouldOmitFromUI"] as? Bool == true
            var content = root
            content.removeValue(forKey: "Children"); content.removeValue(forKey: "Sync")
            let stamp = digest(try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0))
            folders.append(SyncFolder(id: id, parentID: parent, name: title, protected: special, contentStamp: stamp))
            for child in try children(of: root) { try flatten(child, parent: id, folders: &folders, links: &links) }
        } else if let parent {
            let title = (root["URIDictionary"] as? Node)?["title"] as? String ?? root["Title"] as? String ?? ""
            var content = root
            content.removeValue(forKey: "Sync")
            let data = try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0)
            links.append(SyncBookmark(id: id, parentID: parent, title: title,
                                      url: root["URLString"] as? String ?? "", contentStamp: digest(data),
                                      supported: root["WebBookmarkType"] as? String == "WebBookmarkTypeLeaf"))
        }
    }
    private func children(of node: Node) throws -> [Node] {
        guard let value = node["Children"] else { return [] }
        guard let children = value as? [Node] else { throw SyncFailure("A Safari folder has an invalid Children array.") }
        return children
    }
    private func recordIDs(_ node: Node) -> [String] {
        let own = (node["WebBookmarkUUID"] as? String).map { [$0] } ?? []
        return own + (node["Children"] as? [Node] ?? []).flatMap { recordIDs($0) }
    }
    private func find(_ id: String, in root: Node) -> Node? {
        if root["WebBookmarkUUID"] as? String == id { return root }
        for child in root["Children"] as? [Node] ?? [] {
            if let result = find(id, in: child) { return result }
        }
        return nil
    }
    private func makeSnapshot(_ root: Node, data: Data, rootID: String) throws -> Snapshot {
        let allIDs = recordIDs(root)
        guard Set(allIDs).count == allIDs.count else { throw SyncFailure("Safari contains duplicate UUIDs. Refusing an ambiguous scope.") }
        guard let scoped = find(rootID, in: root) else { throw SyncFailure("The selected Safari root no longer exists. Reselect it; sync is paused.") }
        var folders: [SyncFolder] = []
        var links: [SyncBookmark] = []
        try flatten(scoped, parent: nil, folders: &folders, links: &links)
        var allFolders: [SyncFolder] = []
        var allLinks: [SyncBookmark] = []
        for child in try children(of: root) {
            try flatten(child, parent: nil, folders: &allFolders, links: &allLinks)
        }
        return try Snapshot(rootID: rootID, folders: folders, bookmarks: links, revision: digest(data),
                            outsideFolderIDs: Set(allFolders.map(\.id)).subtracting(folders.map(\.id)),
                            outsideBookmarkIDs: Set(allLinks.map(\.id)).subtracting(links.map(\.id))).validated()
    }
    public func choices() throws -> [FolderChoice] {
        let (_, root) = try read()
        var folders: [SyncFolder] = []
        var links: [SyncBookmark] = []
        for child in try children(of: root) {
            if child["WebBookmarkType"] as? String == "WebBookmarkTypeList" {
                var part: [SyncFolder] = []
                try flatten(child, parent: nil, folders: &part, links: &links)
                if part.first?.protected != true { folders.append(contentsOf: part) }
            }
        }
        guard Set(folders.map(\.id)).count == folders.count else { throw SyncFailure("Safari folder UUIDs are ambiguous.") }
        return folderChoices(folders).map {
            FolderChoice(id: $0.id, path: $0.path.replacingOccurrences(of: "BookmarksBar", with: "Favorites")
                .replacingOccurrences(of: "BookmarksMenu", with: "Bookmarks"))
        }
    }
    public func snapshot(rootID: String) throws -> Snapshot {
        let (data, root) = try read()
        return try makeSnapshot(root, data: data, rootID: rootID)
    }
    private func edit(_ root: Node, id: String, transform: (inout Node) throws -> Void) throws -> Node {
        var result = root
        if root["WebBookmarkUUID"] as? String == id { try transform(&result); return result }
        if let children = root["Children"] as? [Node] {
            result["Children"] = try children.map { try edit($0, id: id, transform: transform) }
        }
        return result
    }
    public func apply(_ changes: [Change], to snapshot: Snapshot) async throws -> AppliedIDs {
        guard !changes.isEmpty else { return AppliedIDs() }
        if requireRunning {
            // Running Safari is a precondition, not something the app launches or focuses.
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            process.arguments = ["-x", "Safari"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run(); process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw SyncFailure("Open Safari before syncing. The app will not launch or focus it for you.") }
        }
        let (original, root) = try read()
        guard try makeSnapshot(root, data: original, rootID: snapshot.rootID) == snapshot else {
            throw SyncFailure("Safari changed during sync. No Safari write was made; preview again.")
        }
        var updated = root
        var result = AppliedIDs()
        var allowedFolders = Set(snapshot.folders.map(\.id))
        var allowedLinks = Set(snapshot.bookmarks.map(\.id))
        for change in changes {
            let id = result.folders[change.itemID] ?? result.bookmarks[change.itemID] ?? change.itemID
            let parent = change.parentID.map { result.folders[$0] ?? $0 }
            switch change.kind {
            case .createFolder, .createBookmark:
                guard let parent, allowedFolders.contains(parent) else { throw SyncFailure("A Safari creation targets a location outside the selected scope.") }
                let newID = UUID().uuidString
                let node: Node
                if change.kind == .createFolder {
                    node = ["WebBookmarkType": "WebBookmarkTypeList", "WebBookmarkUUID": newID,
                            "Title": change.title, "Children": [Node]()]
                    result.folders[change.itemID] = newID; allowedFolders.insert(newID)
                } else {
                    guard let url = change.url, SyncBookmark(id: "", parentID: "", title: "", url: url).isWebLink else {
                        throw SyncFailure("Only HTTP/HTTPS bookmark creation is allowed.")
                    }
                    node = ["WebBookmarkType": "WebBookmarkTypeLeaf", "WebBookmarkUUID": newID,
                            "URLString": url, "URIDictionary": ["title": change.title], "dateAdded": Date(),
                            "ReadingListNonSync": ["neverFetchMetadata": true]]
                    result.bookmarks[change.itemID] = newID; allowedLinks.insert(newID)
                }
                updated = try edit(updated, id: parent) { folder in
                    var children = try self.children(of: folder)
                    children.append(node); folder["Children"] = children
                }
            case .deleteFolder, .deleteBookmark:
                guard id != snapshot.rootID,
                      (change.kind == .deleteFolder ? allowedFolders.contains(id) : allowedLinks.contains(id)) else {
                    throw SyncFailure("Refusing deletion outside the selected Safari scope.")
                }
                guard let target = find(id, in: updated), let parent = snapshot.folders.first(where: { $0.id == id })?.parentID
                    ?? snapshot.bookmarks.first(where: { $0.id == id })?.parentID else {
                    throw SyncFailure("A Safari deletion target changed. Preview again.")
                }
                if change.kind == .deleteFolder {
                    let tree = snapshot.subtree(id)
                    guard !snapshot.folders.contains(where: { tree.contains($0.id) && $0.protected }),
                          snapshot.bookmarks.filter({ tree.contains($0.parentID) }).allSatisfy(\.isWebLink) else {
                        throw SyncFailure("A deleted folder contains protected content.")
                    }
                } else {
                    guard snapshot.bookmarks.first(where: { $0.id == id })?.isWebLink == true,
                          target["WebBookmarkType"] as? String == "WebBookmarkTypeLeaf" else {
                        throw SyncFailure("Refusing to delete a special Safari entry.")
                    }
                }
                updated = try edit(updated, id: parent) { folder in
                    var children = folder["Children"] as? [Node] ?? []
                    children.removeAll { $0["WebBookmarkUUID"] as? String == id }
                    folder["Children"] = children
                }
            }
        }
        let replacement = try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0)
        guard let reloaded = try PropertyListSerialization.propertyList(from: replacement, options: [], format: nil) as? Node,
              NSDictionary(dictionary: updated).isEqual(to: reloaded) else { throw SyncFailure("Safari serialization verification failed.") }
        let fm = FileManager.default
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw SyncFailure("Safari plist must be a regular, non-symlink file.") }
        try fm.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backup = backups.appendingPathComponent("Bookmarks-\(UUID().uuidString).plist")
        try original.write(to: backup, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        let candidate = file.deletingLastPathComponent().appendingPathComponent(".safari-linkwarden-\(UUID().uuidString).plist")
        defer { try? fm.removeItem(at: candidate) }
        try replacement.write(to: candidate, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate.path)
        guard try Data(contentsOf: file) == original else { throw SyncFailure("Safari changed before replacement. The stale write was refused.") }
        _ = try fm.replaceItemAt(file, withItemAt: candidate)
        let check = try self.snapshot(rootID: snapshot.rootID)
        guard result.folders.values.allSatisfy({ id in check.folders.contains { $0.id == id } }),
              result.bookmarks.values.allSatisfy({ id in check.bookmarks.contains { $0.id == id } }),
              changes.filter(\.isDeletion).allSatisfy({ change in
                  change.kind == .deleteFolder ? !check.folders.contains { $0.id == change.itemID }
                      : !check.bookmarks.contains { $0.id == change.itemID }
              }) else {
            throw SyncFailure("Safari did not retain the changes. A private backup was kept; no rollback was attempted.")
        }
        let oldBackups = try fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: [.creationDateKey])
            .filter { $0.lastPathComponent.hasPrefix("Bookmarks-") && $0.pathExtension == "plist" }
            .sorted { (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                > (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        for old in oldBackups.dropFirst(20) { try? fm.removeItem(at: old) }
        return result
    }
}
