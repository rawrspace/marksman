import Foundation

public enum SyncPlanner {
    public static func plan(key: String, safari: Snapshot, linkwarden: Snapshot,
                            baseline: Baseline?) throws -> SyncPlan {
        var local = try safari.validated()
        var remote = try linkwarden.validated()
        let old = try trusted(baseline, key: key, local: local, remote: remote)
        var folders = [IDPair(safari: local.rootID, linkwarden: remote.rootID)]
        var bookmarks: [IDPair] = []
        var changes: [Change] = []
        var removedLocalFolders = Set<String>()
        var removedRemoteFolders = Set<String>()
        var removedLocalBookmarks = Set<String>()
        var removedRemoteBookmarks = Set<String>()

        if let old {
            for pair in old.folderPairs where pair.safari != local.rootID {
                let l = local.folders.first { $0.id == pair.safari }
                let r = remote.folders.first { $0.id == pair.linkwarden }
                if let l, let r {
                    guard !l.protected && !r.protected else { throw SyncFailure("A paired folder became a special entry. Review the selected scope.") }
                    folders.append(pair); continue
                }
                guard l != nil || r != nil else { continue }
                if (l == nil && local.outsideFolderIDs.contains(pair.safari))
                    || (r == nil && remote.outsideFolderIDs.contains(pair.linkwarden)) {
                    throw SyncFailure("A paired folder moved outside the selected scope. Review the folder pair before syncing.")
                }
                let side: Side = l == nil ? .linkwarden : .safari
                let live = l == nil ? remote : local
                let previous = l == nil ? old.linkwarden : old.safari
                let id = l == nil ? pair.linkwarden : pair.safari
                let tree = live.subtree(id)
                let oldTree = previous.subtree(id)
                let liveFolders = live.folders.filter { tree.contains($0.id) }
                let oldFolders = previous.folders.filter { oldTree.contains($0.id) }
                let liveLinks = live.bookmarks.filter { tree.contains($0.parentID) }
                let oldLinks = previous.bookmarks.filter { oldTree.contains($0.parentID) }
                guard Set(liveFolders.map(\.id)) == Set(oldFolders.map(\.id)),
                      liveFolders.allSatisfy({ oldFolders.contains($0) }),
                      Set(liveLinks.map(\.id)) == Set(oldLinks.map(\.id)),
                      liveLinks.allSatisfy({ oldLinks.contains($0) }),
                      !liveFolders.contains(where: \.protected),
                      liveLinks.allSatisfy(\.isWebLink) else {
                    throw SyncFailure("A folder deletion conflicts with changes or protected content. Resolve it in Safari/Linkwarden, then preview again.")
                }
                let other = l == nil ? local : remote
                let survivingFolders = Set(other.folders.map(\.id)).union(other.outsideFolderIDs)
                let survivingLinks = Set(other.bookmarks.map(\.id)).union(other.outsideBookmarkIDs)
                for mapping in old.folderPairs {
                    let target = l == nil ? mapping.linkwarden : mapping.safari
                    let counterpart = l == nil ? mapping.safari : mapping.linkwarden
                    if tree.contains(target), survivingFolders.contains(counterpart) {
                        throw SyncFailure("A folder deletion conflicts with a move. No changes were made.")
                    }
                }
                for mapping in old.bookmarkPairs {
                    let target = l == nil ? mapping.linkwarden : mapping.safari
                    let counterpart = l == nil ? mapping.safari : mapping.linkwarden
                    if liveLinks.contains(where: { $0.id == target }), survivingLinks.contains(counterpart) {
                        throw SyncFailure("A folder deletion conflicts with a moved bookmark. No changes were made.")
                    }
                }
                changes.append(Change(side: side, kind: .deleteFolder, itemID: id, title: (l ?? r)!.name))
                if side == .safari {
                    removedLocalFolders.formUnion(tree); removedLocalBookmarks.formUnion(liveLinks.map(\.id))
                } else {
                    removedRemoteFolders.formUnion(tree); removedRemoteBookmarks.formUnion(liveLinks.map(\.id))
                }
            }
            // A parent deletion subsumes its descendants; do not send cascading DELETEs twice.
            changes = changes.filter { change in
                let tree = change.side == .safari ? local : remote
                return !changes.contains { other in
                    other.side == change.side && other.itemID != change.itemID
                        && tree.subtree(other.itemID).contains(change.itemID)
                }
            }
            local.folders.removeAll { removedLocalFolders.contains($0.id) }
            remote.folders.removeAll { removedRemoteFolders.contains($0.id) }
            local.bookmarks.removeAll { removedLocalBookmarks.contains($0.id) }
            remote.bookmarks.removeAll { removedRemoteBookmarks.contains($0.id) }
            folders.removeAll { removedLocalFolders.contains($0.safari) || removedRemoteFolders.contains($0.linkwarden) }

            for pair in old.bookmarkPairs {
                if removedLocalBookmarks.contains(pair.safari) || removedRemoteBookmarks.contains(pair.linkwarden) { continue }
                let l = local.bookmarks.first { $0.id == pair.safari }
                let r = remote.bookmarks.first { $0.id == pair.linkwarden }
                if l != nil && r != nil { bookmarks.append(pair); continue }
                guard l != nil || r != nil else { continue }
                if (l == nil && local.outsideBookmarkIDs.contains(pair.safari))
                    || (r == nil && remote.outsideBookmarkIDs.contains(pair.linkwarden)) {
                    throw SyncFailure("A paired bookmark moved outside the selected scope. Review it before syncing.")
                }
                let missingOld = l == nil ? old.safari.bookmarks.first { $0.id == pair.safari }
                    : old.linkwarden.bookmarks.first { $0.id == pair.linkwarden }
                let missingNow = l == nil ? local : remote
                if let missingOld {
                    let twins = missingNow.bookmarks.filter {
                        $0.parentID == missingOld.parentID && $0.url == missingOld.url
                    }
                    if !twins.isEmpty {
                        // A duplicate copy was removed (e.g. Linkwarden dedup) while an identical copy
                        // remains in the same folder: the bookmark still exists, so re-pair to the twin.
                        let claimed = Set((old.bookmarkPairs.map { l == nil ? $0.safari : $0.linkwarden })
                            + bookmarks.map { l == nil ? $0.safari : $0.linkwarden })
                        let free = twins.filter { !claimed.contains($0.id) }
                        guard free.count == 1 else {
                            let folder = (l == nil ? old.safari : old.linkwarden).folders
                                .first { $0.id == missingOld.parentID }?.name ?? "?"
                            throw SyncFailure("A deletion involves duplicate URLs (\(missingOld.url) in \"\(folder)\"). Resolve the duplicate ambiguity before syncing.")
                        }
                        bookmarks.append(l == nil ? IDPair(safari: free[0].id, linkwarden: pair.linkwarden)
                                                  : IDPair(safari: pair.safari, linkwarden: free[0].id))
                        continue
                    }
                }
                let survivor = l ?? r!
                let previous = l == nil
                    ? old.linkwarden.bookmarks.first { $0.id == pair.linkwarden }
                    : old.safari.bookmarks.first { $0.id == pair.safari }
                guard survivor == previous, survivor.isWebLink else {
                    throw SyncFailure("A bookmark deletion conflicts with an edit or move. No changes were made.")
                }
                let side: Side = l == nil ? .linkwarden : .safari
                changes.append(Change(side: side, kind: .deleteBookmark, itemID: survivor.id, title: survivor.title, url: survivor.url))
                if side == .safari { local.bookmarks.removeAll { $0.id == survivor.id } }
                else { remote.bookmarks.removeAll { $0.id == survivor.id } }
            }
        }

        var index = 0
        while index < folders.count {
            let pair = folders[index]
            let localChildren = local.folders.filter { $0.parentID == pair.safari && !$0.protected }
            let remoteChildren = remote.folders.filter { $0.parentID == pair.linkwarden && !$0.protected }
            try uniqueNames(localChildren.filter { child in !folders.contains { $0.safari == child.id } })
            try uniqueNames(remoteChildren.filter { child in !folders.contains { $0.linkwarden == child.id } })
            for child in localChildren where !folders.contains(where: { $0.safari == child.id }) {
                if let counterpart = remoteChildren.first(where: { candidate in
                    candidate.name == child.name && !folders.contains(where: { $0.linkwarden == candidate.id })
                }) {
                    folders.append(IDPair(safari: child.id, linkwarden: counterpart.id))
                } else {
                    guard !remoteChildren.contains(where: { $0.name == child.name }) else {
                        throw SyncFailure("A folder move conflicts with a same-named sibling. Resolve the ambiguity before syncing.")
                    }
                    let id = "$new-folder-\(child.id)"
                    remote.folders.append(SyncFolder(id: id, parentID: pair.linkwarden, name: child.name))
                    changes.append(Change(side: .linkwarden, kind: .createFolder, itemID: id, parentID: pair.linkwarden, title: child.name))
                    folders.append(IDPair(safari: child.id, linkwarden: id))
                }
            }
            for child in remoteChildren where !folders.contains(where: { $0.linkwarden == child.id }) {
                guard !localChildren.contains(where: { $0.name == child.name }) else {
                    throw SyncFailure("A folder move conflicts with a same-named sibling. Resolve the ambiguity before syncing.")
                }
                let id = "$new-folder-\(child.id)"
                local.folders.append(SyncFolder(id: id, parentID: pair.safari, name: child.name))
                changes.append(Change(side: .safari, kind: .createFolder, itemID: id, parentID: pair.safari, title: child.name))
                folders.append(IDPair(safari: id, linkwarden: child.id))
            }
            index += 1
        }
        let pairedLocalFolders = Set(folders.map(\.safari))
        let pairedRemoteFolders = Set(folders.map(\.linkwarden))
        guard local.folders.filter({ !$0.protected }).allSatisfy({ pairedLocalFolders.contains($0.id) }),
              remote.folders.filter({ !$0.protected }).allSatisfy({ pairedRemoteFolders.contains($0.id) }) else {
            throw SyncFailure("A folder move or special hierarchy needs review.")
        }
        for pair in folders {
            let localLinks = local.bookmarks.filter { $0.parentID == pair.safari && $0.isWebLink }
            let remoteLinks = remote.bookmarks.filter { $0.parentID == pair.linkwarden && $0.isWebLink }
            for link in localLinks where !bookmarks.contains(where: { $0.safari == link.id }) {
                if let match = remoteLinks.first(where: { candidate in
                    candidate.url == link.url && !bookmarks.contains(where: { $0.linkwarden == candidate.id })
                }) {
                    bookmarks.append(IDPair(safari: link.id, linkwarden: match.id))
                } else if !remote.bookmarks.contains(where: { $0.parentID == pair.linkwarden && $0.url == link.url }) {
                    let id = "$new-link-\(link.id)"
                    changes.append(Change(side: .linkwarden, kind: .createBookmark, itemID: id,
                                          parentID: pair.linkwarden, title: link.title, url: link.url))
                    remote.bookmarks.append(SyncBookmark(id: id, parentID: pair.linkwarden, title: link.title, url: link.url))
                    bookmarks.append(IDPair(safari: link.id, linkwarden: id))
                }
            }
            for link in remoteLinks where !bookmarks.contains(where: { $0.linkwarden == link.id }) {
                if !local.bookmarks.contains(where: { $0.parentID == pair.safari && $0.url == link.url }) {
                    let id = "$new-link-\(link.id)"
                    changes.append(Change(side: .safari, kind: .createBookmark, itemID: id,
                                          parentID: pair.safari, title: link.title, url: link.url))
                    local.bookmarks.append(SyncBookmark(id: id, parentID: pair.safari, title: link.title, url: link.url))
                    bookmarks.append(IDPair(safari: id, linkwarden: link.id))
                }
            }
        }
        func needsDeletionReview(_ side: Side, snapshot: Snapshot) -> Bool {
            let deletions = changes.filter { $0.side == side && $0.isDeletion }
            let count = deletions.reduce(0) { count, change in
                if change.kind == .deleteFolder {
                    let tree = snapshot.subtree(change.itemID)
                    return count + tree.count + snapshot.bookmarks.filter { tree.contains($0.parentID) }.count
                }
                return count + 1
            }
            let total = max(1, snapshot.folders.count + snapshot.bookmarks.count - 1)
            return count > 1000 || Double(count) / Double(total) > 0.2
        }
        return SyncPlan(key: key, safari: safari, linkwarden: linkwarden, changes: changes,
                        folderPairs: folders, bookmarkPairs: bookmarks, bootstrap: old == nil,
                        largeDeletion: changes.contains(where: { $0.kind == .deleteFolder })
                            || needsDeletionReview(.safari, snapshot: safari)
                            || needsDeletionReview(.linkwarden, snapshot: linkwarden),
                        expectedBaseline: old)
    }

    private static func uniqueNames(_ folders: [SyncFolder]) throws {
        guard Set(folders.map(\.name)).count == folders.count else {
            throw SyncFailure("Two sibling folders have the same name. Rename them to remove the ambiguity, then preview again.")
        }
    }

    private static func trusted(_ baseline: Baseline?, key: String, local: Snapshot, remote: Snapshot) throws -> Baseline? {
        guard let baseline else { return nil }
        guard baseline.version == 1, baseline.key == key,
              baseline.safari.rootID == local.rootID, baseline.linkwarden.rootID == remote.rootID else {
            throw SyncFailure("Saved state belongs to another pair. A fresh merge preview is required.")
        }
        _ = try baseline.safari.validated(); _ = try baseline.linkwarden.validated()
        for pairs in [baseline.folderPairs, baseline.bookmarkPairs] {
            guard Set(pairs.map(\.safari)).count == pairs.count,
                  Set(pairs.map(\.linkwarden)).count == pairs.count else {
                throw SyncFailure("Saved mappings are ambiguous. A fresh merge preview is required.")
            }
        }
        guard baseline.folderPairs.contains(IDPair(safari: local.rootID, linkwarden: remote.rootID)),
              baseline.folderPairs.allSatisfy({ pair in
                  baseline.safari.folders.contains { $0.id == pair.safari }
                      && baseline.linkwarden.folders.contains { $0.id == pair.linkwarden }
              }), baseline.bookmarkPairs.allSatisfy({ pair in
                  baseline.safari.bookmarks.contains { $0.id == pair.safari }
                      && baseline.linkwarden.bookmarks.contains { $0.id == pair.linkwarden }
              }) else { throw SyncFailure("Saved mappings reference missing items. A recovery preview is required.") }
        return baseline
    }
}
