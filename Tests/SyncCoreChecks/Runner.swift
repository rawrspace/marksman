import Foundation
import SyncCore

@MainActor private var failures = 0
@MainActor
func expect(_ condition: Bool, file: StaticString = #filePath, line: UInt = #line) {
    if !condition {
        failures += 1
        print("FAIL \(file):\(line)")
    }
}
@MainActor
func expectEqual<T: Equatable>(_ actual: T, _ expected: T, file: StaticString = #filePath, line: UInt = #line) {
    expect(actual == expected, file: file, line: line)
}
@MainActor
func expectThrows<T>(file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> T) {
    do { _ = try body(); expect(false, file: file, line: line) } catch {}
}
@MainActor
func expectAsyncThrows<T>(file: StaticString = #filePath, line: UInt = #line, _ body: () async throws -> T) async {
    do { _ = try await body(); expect(false, file: file, line: line) } catch {}
}

@main
enum Runner {
    @MainActor static func main() async {
        if CommandLine.arguments.contains("--safari-readonly") {
            do {
                let adapter = SafariBookmarks()
                let choices = try await adapter.choices()
                for choice in choices { _ = try await adapter.snapshot(rootID: choice.id) }
                print("PASS read-only production Safari parsing: \(choices.count) selectable folders; no bookmark contents displayed or data modified")
            } catch {
                print("FAIL read-only Safari parsing: \(error.localizedDescription)")
                exit(1)
            }
            return
        }
        var count = 0
        func check(_ name: String, _ body: () async throws -> Void) async {
            let before = failures
            do { try await body() }
            catch { failures += 1; print("FAIL \(name): \(error.localizedDescription)") }
            count += 1
            if failures == before { print("PASS \(name)") }
        }
        let planner = PlannerChecks()
        await check("bootstrap/nested empty folders") { try planner.testBootstrapMergesBothDirectionsAndNestedEmptyFolders() }
        await check("folder-local URLs and duplicates") { try planner.testSameURLInDifferentFoldersIsPreservedButDuplicateCopyIsNotCreated() }
        await check("known deletion and review") { try planner.testKnownDeletionIsNotResurrectedAndRequiresReviewForSmallTree() }
        await check("delete/edit and scope-move conflicts") { try planner.testDeletionAgainstEditedSurvivorOrMovePauses() }
        await check("duplicate deletion re-pairs to twin") { try planner.testDeletingPairedDuplicateRePairsToRemainingTwin() }
        await check("duplicate deletion with paired twins pauses") { try planner.testDeletingPairedDuplicateWithOnlyPairedTwinsStillPauses() }
        await check("stable renamed folder IDs") { try planner.testStableFolderIDsKeepRenamesAndMovesLocal() }
        await check("folder deletion and new descendants") { try planner.testFolderCascadeDeletionIsReviewedAndConflictingDescendantsAreProtected() }
        await check("special entries and ambiguous names") { try planner.testSpecialLinksAreNotCopiedAndAmbiguousNamesStopPlanning() }
        let adapters = AdapterChecks()
        await check("Safari batch round-trip and surgical deletion") { try await adapters.safariRoundTrip() }
        await check("Safari stale/out-of-scope writes rejected") { try await adapters.safariGuards() }
        await check("Safari empty folders with omitted Children") { try await adapters.safariEmptyFolderWithoutChildren() }
        await check("Linkwarden complete paginated reads") { try await adapters.remotePagination() }
        await check("Linkwarden index lag and bad reads rejected") { try await adapters.remoteIncomplete() }
        await check("Linkwarden create payload and denied deletion") { try await adapters.remoteWrites() }
        let session = SessionChecks()
        await check("persistent baseline/restart/deletion") { try await session.persistence() }
        await check("missing/corrupt baseline requires approval") { try await session.recovery() }
        await check("failed writes do not advance baseline") { try await session.partialFailure() }
        await check("partial-run recovery avoids duplicates") { try await session.recoverPartialRun() }
        await check("stale preview and unconfirmed deletion") { try await session.stalePreviewAndUnconfirmedDelete() }
        print("\(count) checks; \(failures) failures")
        if failures > 0 { exit(1) }
    }
}
