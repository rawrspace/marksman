import Foundation
import SyncCore

@MainActor
final class PlannerChecks {
    func snapshot(_ root: String, links: [SyncBookmark] = [], children: [SyncFolder] = []) -> Snapshot {
        Snapshot(rootID: root, folders: [SyncFolder(id: root, parentID: nil, name: root)] + children, bookmarks: links)
    }
    func link(_ id: String, _ parent: String, url: String = "https://example.com", title: String = "Title") -> SyncBookmark {
        SyncBookmark(id: id, parentID: parent, title: title, url: url)
    }
    func baseline(_ l: Snapshot, _ r: Snapshot) throws -> Baseline {
        let plan = try SyncPlanner.plan(key: "pair", safari: l, linkwarden: r, baseline: nil)
        expect(plan.changes.isEmpty)
        return Baseline(key: "pair", safari: l, linkwarden: r, folderPairs: plan.folderPairs, bookmarkPairs: plan.bookmarkPairs)
    }
    func testBootstrapMergesBothDirectionsAndNestedEmptyFolders() throws {
        let l = snapshot("L", links: [link("a", "child")], children: [
            SyncFolder(id: "child", parentID: "L", name: "Work"),
            SyncFolder(id: "empty", parentID: "child", name: "Empty"),
        ])
        let r = snapshot("R", links: [link("b", "R", url: "http://example.com")])
        let plan = try SyncPlanner.plan(key: "pair", safari: l, linkwarden: r, baseline: nil)
        expect(plan.bootstrap)
        expect(!plan.changes.contains(where: \.isDeletion))
        expectEqual(plan.changes.filter { $0.kind == .createFolder }.count, 2)
        expectEqual(plan.changes.filter { $0.kind == .createBookmark }.count, 2)
        expectEqual(plan.changes.first { $0.title == "Empty" }?.parentID, "$new-folder-child")
    }
    func testSameURLInDifferentFoldersIsPreservedButDuplicateCopyIsNotCreated() throws {
        let l = snapshot("L", links: [link("a", "L"), link("duplicate", "L"), link("c", "child")],
                         children: [SyncFolder(id: "child", parentID: "L", name: "Work")])
        let plan = try SyncPlanner.plan(key: "pair", safari: l, linkwarden: snapshot("R"), baseline: nil)
        expectEqual(plan.changes.filter { $0.kind == .createBookmark }.count, 2)
    }
    func testKnownDeletionIsNotResurrectedAndRequiresReviewForSmallTree() throws {
        let l = snapshot("L", links: [link("a", "L")])
        let r = snapshot("R", links: [link("b", "R")])
        let plan = try SyncPlanner.plan(key: "pair", safari: snapshot("L"), linkwarden: r, baseline: baseline(l, r))
        expectEqual(plan.changes.map(\.kind), [.deleteBookmark])
        expectEqual(plan.changes.first?.side, .linkwarden)
        expect(plan.needsApproval)
    }
    func testDeletionAgainstEditedSurvivorOrMovePauses() throws {
        let l = snapshot("L", links: [link("a", "L")])
        let r = snapshot("R", links: [link("b", "R")])
        let old = try baseline(l, r)
        expectThrows { try SyncPlanner.plan(key: "pair", safari: snapshot("L"),
                                            linkwarden: snapshot("R", links: [link("b", "R", title: "Edited")]), baseline: old) }
        var moved = snapshot("L")
        moved.outsideBookmarkIDs = ["a"]
        expectThrows { try SyncPlanner.plan(key: "pair", safari: moved, linkwarden: r, baseline: old) }
    }
    func testDeletingPairedDuplicateRePairsToRemainingTwin() throws {
        let l = snapshot("L", links: [link("a", "L"), link("duplicate", "L")])
        let r = snapshot("R", links: [link("b", "R")])
        let old = try baseline(l, r)
        let plan = try SyncPlanner.plan(key: "pair", safari: snapshot("L", links: [link("duplicate", "L")]),
                                        linkwarden: r, baseline: old)
        expect(plan.changes.isEmpty)
        expectEqual(plan.bookmarkPairs, [IDPair(safari: "duplicate", linkwarden: "b")])
        // Same on the Linkwarden side (e.g. server-side dedup removed the paired copy).
        let r2 = snapshot("R", links: [link("b", "R"), link("b2", "R")])
        let old2 = try baseline(snapshot("L", links: [link("a", "L")]), r2)
        let plan2 = try SyncPlanner.plan(key: "pair", safari: snapshot("L", links: [link("a", "L")]),
                                         linkwarden: snapshot("R", links: [link("b2", "R")]), baseline: old2)
        expect(plan2.changes.isEmpty)
        expectEqual(plan2.bookmarkPairs, [IDPair(safari: "a", linkwarden: "b2")])
    }
    func testDeletingPairedDuplicateWithOnlyPairedTwinsStillPauses() throws {
        let l = snapshot("L", links: [link("a", "L"), link("a2", "L")])
        let r = snapshot("R", links: [link("b", "R"), link("b2", "R")])
        let old = try baseline(l, r)
        expectEqual(old.bookmarkPairs.count, 2)
        expectThrows { try SyncPlanner.plan(key: "pair", safari: snapshot("L", links: [link("a2", "L")]),
                                            linkwarden: snapshot("R", links: [link("b", "R")]), baseline: old) }
    }
    func testStableFolderIDsKeepRenamesAndMovesLocal() throws {
        let l = snapshot("L", children: [SyncFolder(id: "lc", parentID: "L", name: "Work")])
        let r = snapshot("R", children: [SyncFolder(id: "rc", parentID: "R", name: "Work")])
        let old = try baseline(l, r)
        let renamed = snapshot("L", children: [SyncFolder(id: "lc", parentID: "L", name: "Projects")])
        expect(try SyncPlanner.plan(key: "pair", safari: renamed, linkwarden: r, baseline: old).changes.isEmpty)
    }
    func testFolderCascadeDeletionIsReviewedAndConflictingDescendantsAreProtected() throws {
        let l = snapshot("L", links: [link("a", "lc")], children: [SyncFolder(id: "lc", parentID: "L", name: "Work")])
        let r = snapshot("R", links: [link("b", "rc")], children: [SyncFolder(id: "rc", parentID: "R", name: "Work")])
        let old = try baseline(l, r)
        let plan = try SyncPlanner.plan(key: "pair", safari: snapshot("L"), linkwarden: r, baseline: old)
        expectEqual(plan.changes.map(\.kind), [.deleteFolder])
        expect(plan.needsApproval)
        var edited = r
        edited.bookmarks.append(link("new", "rc", url: "https://new.example.com"))
        expectThrows { try SyncPlanner.plan(key: "pair", safari: snapshot("L"), linkwarden: edited, baseline: old) }
    }
    func testSpecialLinksAreNotCopiedAndAmbiguousNamesStopPlanning() throws {
        let l = snapshot("L", links: [link("a", "L", url: "javascript:alert(1)")])
        expect(try SyncPlanner.plan(key: "pair", safari: l, linkwarden: snapshot("R"), baseline: nil).changes.isEmpty)
        let ambiguous = snapshot("L", children: [
            SyncFolder(id: "a", parentID: "L", name: "Same"), SyncFolder(id: "b", parentID: "L", name: "Same"),
        ])
        expectThrows { try SyncPlanner.plan(key: "pair", safari: ambiguous, linkwarden: snapshot("R"), baseline: nil) }
    }
}
