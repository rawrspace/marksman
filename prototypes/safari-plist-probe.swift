// THROWAWAY PROTOTYPE: Does a native plist edit preserve Safari's bookmark tree?
// Run: swift prototypes/safari-plist-probe.swift
// The default only writes disposable copies. Live modes require separate approval.

import Foundation

typealias Node = [String: Any]

let files = FileManager.default
let source = files.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Safari/Bookmarks.plist")
let backupDirectory = files.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/SafariLinkwardenSync-PROTOTYPE/backups")
let folderID = "C07B6D7E-F0A8-42D0-951E-761485FFCA35"
let nestedID = "9D68E896-BCB6-4939-B6EF-FB8ED2381D21"
let bookmarkID = "97650AB1-1D4B-49CB-893B-1EF275D9D040"
let probeIDs = Set([folderID, nestedID, bookmarkID])
let folderTitle = "Linkwarden Sync PROTOTYPE"
let bookmarkURL = "https://example.com/?safari-linkwarden-sync-prototype"
let returnMarker = "Sync probe - iCloud return"

struct Refusal: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Refusal(message) }
}

func decode(_ data: Data) throws -> Node {
    guard let root = try PropertyListSerialization.propertyList(
        from: data, options: [], format: nil
    ) as? Node else {
        throw Refusal("The plist root is not a dictionary.")
    }
    return root
}

func encode(_ root: Node) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
}

func equal(_ lhs: Node, _ rhs: Node) -> Bool {
    NSDictionary(dictionary: lhs).isEqual(to: rhs)
}

func records(_ node: Node) -> [Node] {
    [node] + ((node["Children"] as? [Node]) ?? []).flatMap { records($0) }
}

func ids(_ node: Node) -> [String] {
    records(node).compactMap { $0["WebBookmarkUUID"] as? String }
}

func editFavorites(_ root: Node, edit: (inout [Node]) throws -> Void) throws -> Node {
    guard var children = root["Children"] as? [Node] else {
        throw Refusal("The plist has no supported root Children array.")
    }
    let matches = children.indices.filter {
        children[$0]["Title"] as? String == "BookmarksBar"
            && children[$0]["WebBookmarkType"] as? String == "WebBookmarkTypeList"
    }
    try require(matches.count == 1, "Expected exactly one Safari Favorites root.")
    let index = matches[0]
    guard var bookmarks = children[index]["Children"] as? [Node] else {
        throw Refusal("Favorites has no supported Children array.")
    }
    try edit(&bookmarks)
    children[index]["Children"] = bookmarks
    var result = root
    result["Children"] = children
    return result
}

func addingProbe(_ root: Node) throws -> Node {
    let existingIDs = ids(root)
    try require(Set(existingIDs).count == existingIDs.count, "Existing UUIDs are ambiguous.")
    try require(probeIDs.isDisjoint(with: existingIDs), "Probe IDs already exist; use --live-status.")
    let bookmark: Node = [
        "WebBookmarkType": "WebBookmarkTypeLeaf",
        "WebBookmarkUUID": bookmarkID,
        "URLString": bookmarkURL,
        "URIDictionary": ["title": "Sync probe - example.com"],
        "dateAdded": Date(),
        "ReadingListNonSync": ["neverFetchMetadata": true],
    ]
    let nested: Node = [
        "WebBookmarkType": "WebBookmarkTypeList",
        "WebBookmarkUUID": nestedID,
        "Title": "Nested PROTOTYPE",
        "Children": [bookmark],
    ]
    let folder: Node = [
        "WebBookmarkType": "WebBookmarkTypeList",
        "WebBookmarkUUID": folderID,
        "Title": folderTitle,
        "Children": [nested],
    ]
    return try editFavorites(root) { children in
        try require(
            !children.contains { $0["Title"] as? String == folderTitle },
            "A same-named folder already exists; refusing to guess."
        )
        children.append(folder)
    }
}

func removingProbe(_ root: Node) throws -> Node {
    try editFavorites(root) { children in
        let matches = children.indices.filter { children[$0]["WebBookmarkUUID"] as? String == folderID }
        try require(matches.count == 1, "The original probe folder is missing or moved; no cleanup attempted.")
        let folder = children[matches[0]]
        try require(
            Set(ids(folder)) == probeIDs && records(folder).count == 3,
            "The probe contains unexpected items; refusing to remove them."
        )
        let bookmark = records(folder).first { $0["WebBookmarkUUID"] as? String == bookmarkID }
        try require(bookmark?["URLString"] as? String == bookmarkURL, "The test URL changed; cleanup needs review.")
        children.remove(at: matches[0])
    }
}

func report(_ state: Node) throws {
    let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: data, as: UTF8.self))
}

func probeState(_ root: Node) -> Node {
    let found = records(root).filter {
        guard let id = $0["WebBookmarkUUID"] as? String else { return false }
        return probeIDs.contains(id)
    }
    let bookmark = found.first { $0["WebBookmarkUUID"] as? String == bookmarkID }
    let title = (bookmark?["URIDictionary"] as? Node)?["title"] as? String
    return [
        "probe_record_count": found.count,
        "all_probe_ids_present": Set(found.compactMap { $0["WebBookmarkUUID"] as? String }) == probeIDs,
        "test_url_unchanged": bookmark?["URLString"] as? String == bookmarkURL,
        "icloud_return_marker_present": title == returnMarker,
        "probe_records_with_sync_metadata": found.filter { $0["Sync"] != nil }.count,
    ]
}

// This rejects an already-stale snapshot, not an uncooperative writer racing the replacement.
func replaceIfUnchanged(_ target: URL, expected: Data, replacement: Data) throws {
    let values = try target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    try require(values.isRegularFile == true && values.isSymbolicLink != true, "Target must be a regular, non-symlink file.")
    let candidate = target.deletingLastPathComponent()
        .appendingPathComponent(".safari-sync-PROTOTYPE-\(UUID().uuidString).plist")
    defer { try? files.removeItem(at: candidate) }
    try replacement.write(to: candidate, options: .withoutOverwriting)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate.path)
    try require(try Data(contentsOf: target) == expected, "The source changed; refusing a stale overwrite.")
    _ = try files.replaceItemAt(target, withItemAt: candidate)
}

func scratchCheck(_ original: Data, label: String) throws {
    let root = try decode(original)
    let added = try addingProbe(root)
    let directory = files.temporaryDirectory
        .appendingPathComponent("safari-sync-PROTOTYPE-\(UUID().uuidString)", isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: directory) }
    let copy = directory.appendingPathComponent("Bookmarks.plist")
    try original.write(to: copy, options: .withoutOverwriting)
    try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: copy.path)
    let addedData = try encode(added)
    try replaceIfUnchanged(copy, expected: original, replacement: addedData)
    let reloaded = try decode(Data(contentsOf: copy))
    try require(equal(reloaded, added), "The add round-trip changed plist values.")
    let restored = try removingProbe(reloaded)
    try require(equal(restored, root), "Cleanup changed pre-existing plist values.")
    let restoredData = try encode(restored)
    try replaceIfUnchanged(copy, expected: addedData, replacement: restoredData)
    try require(equal(try decode(Data(contentsOf: copy)), root), "The final round-trip changed existing values.")
    let permissions = try files.attributesOfItem(atPath: copy.path)[.posixPermissions] as? NSNumber
    try require(permissions?.intValue == 0o640, "Replacement did not preserve file permissions.")
    var rejectedStaleWrite = false
    do {
        try replaceIfUnchanged(copy, expected: Data("stale".utf8), replacement: addedData)
    } catch let error as Refusal {
        rejectedStaleWrite = error.description.contains("source changed")
    }
    try require(rejectedStaleWrite, "A stale snapshot was not rejected.")
    try require(equal(try decode(Data(contentsOf: copy)), root), "Rejected write changed the copy.")
    try files.removeItem(at: directory)
    try report([
        "mode": label,
        "existing_record_count": records(root).count,
        "added_probe_records": 3,
        "add_and_remove_preserved_all_original_values": true,
        "unknown_fields_and_date_data_types_preserved": true,
        "file_permissions_preserved": true,
        "stale_write_rejected": true,
        "temporary_copy_removed": !files.fileExists(atPath: directory.path),
        "live_bookmarks_modified": false,
    ])
}

func syntheticPlist() throws -> Data {
    try encode([
        "WebBookmarkType": "WebBookmarkTypeList",
        "WebBookmarkUUID": "synthetic-root",
        "WebBookmarkFileVersion": 1,
        "UnknownRootData": Data([0, 1, 2, 255]),
        "Children": [[
            "WebBookmarkType": "WebBookmarkTypeList",
            "WebBookmarkUUID": "synthetic-favorites",
            "Title": "BookmarksBar",
            "UnknownFolderMetadata": ["flag": true, "number": 17, "real": 1.25],
            "Children": [[
                "WebBookmarkType": "WebBookmarkTypeLeaf",
                "WebBookmarkUUID": "synthetic-existing",
                "URLString": "https://example.org/existing#keep",
                "URIDictionary": ["title": "Existing synthetic bookmark"],
                "dateAdded": Date(timeIntervalSinceReferenceDate: 123456),
                "Sync": ["OpaqueData": Data([4, 5, 6])],
            ]],
        ], [
            "WebBookmarkType": "WebBookmarkTypeProxy",
            "WebBookmarkUUID": "synthetic-history",
            "Title": "History",
            "WebBookmarkIdentifier": "History",
        ]],
    ])
}

func liveChange(remove: Bool) throws {
    let original = try Data(contentsOf: source)
    let root = try decode(original)
    let updated = try remove ? removingProbe(root) : addingProbe(root)
    let replacement = try encode(updated)
    let roundTrip = try decode(replacement)
    try require(equal(roundTrip, updated), "Serialization changed the planned tree.")
    if !remove {
        try require(equal(try removingProbe(roundTrip), root), "The plan changes unrelated data.")
    }
    try files.createDirectory(
        at: backupDirectory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
    )
    let backup = backupDirectory.appendingPathComponent("Bookmarks-\(UUID().uuidString).plist")
    try original.write(to: backup, options: .withoutOverwriting)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
    try replaceIfUnchanged(source, expected: original, replacement: replacement)
    try report([
        "mode": remove ? "live-remove" : "live-create",
        "backup": backup.path,
        "post_write_probe_state": probeState(try decode(Data(contentsOf: source))),
        "safari_reload_verified": false,
        "icloud_propagation_verified": false,
        "whole_file_backup_restored": false,
    ])
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    try require(arguments.count <= 1, "Expected zero or one mode flag.")
    switch arguments.first ?? "--scratch" {
    case "--scratch":
        try scratchCheck(syntheticPlist(), label: "synthetic-scratch")
        try scratchCheck(Data(contentsOf: source), label: "safari-scratch-copy")
    case "--live-create":
        try liveChange(remove: false)
    case "--live-remove":
        try liveChange(remove: true)
    case "--live-status":
        try report([
            "mode": "live-status-read-only",
            "probe_state": probeState(try decode(Data(contentsOf: source))),
            "live_bookmarks_modified": false,
        ])
    default:
        throw Refusal("Modes: --scratch (default), --live-status, --live-create, --live-remove. Live mutations require separate approval.")
    }
} catch {
    let message = (error as? Refusal)?.description
        ?? "Foundation operation failed (\((error as NSError).domain), \((error as NSError).code)); no bookmark contents logged."
    fputs("PROTOTYPE STOPPED: \(message)\n", stderr)
    exit(1)
}
