import Foundation
import SyncCore

final class HTTPFixture: URLProtocol, @unchecked Sendable {
    static var handler: ((URLRequest) throws -> (Int, [String: Any]))?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "localhost" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw SyncFailure("Missing HTTP fixture.") }
            let (status, json) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: json))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@MainActor
final class AdapterChecks {
    typealias Node = [String: Any]
    func directory() throws -> URL {
        let value = FileManager.default.temporaryDirectory.appendingPathComponent("SafariLinkwardenSync-CHECK-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: value, withIntermediateDirectories: false)
        return value
    }
    func fixture() -> Node {
        ["WebBookmarkType": "WebBookmarkTypeList", "WebBookmarkUUID": "root",
         "OpaqueData": Data([1, 2, 255]), "Children": [[
            "WebBookmarkType": "WebBookmarkTypeList", "WebBookmarkUUID": "favorites",
            "Title": "BookmarksBar", "Unknown": ["keep": true], "Children": [[
                "WebBookmarkType": "WebBookmarkTypeList", "WebBookmarkUUID": "selected",
                "Title": "Selected", "Children": [[
                    "WebBookmarkType": "WebBookmarkTypeLeaf", "WebBookmarkUUID": "original",
                    "URLString": "https://example.org/original", "URIDictionary": ["title": "Original"],
                    "dateAdded": Date(timeIntervalSinceReferenceDate: 12345), "Opaque": Data([7, 8]),
                ]],
            ], [
                "WebBookmarkType": "WebBookmarkTypeLeaf", "WebBookmarkUUID": "outside",
                "URLString": "https://outside.example", "URIDictionary": ["title": "Outside"],
            ]],
         ]]]
    }
    func write(_ value: Node, to file: URL) throws {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).write(to: file)
    }
    func safariRoundTrip() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Bookmarks.plist")
        let original = fixture()
        try write(original, to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        let adapter = SafariBookmarks(file: file, backupDirectory: dir.appendingPathComponent("backups"), requireRunning: false)
        let before = try await adapter.snapshot(rootID: "selected")
        expect(before.outsideBookmarkIDs.contains("outside"))
        let result = try await adapter.apply([
            Change(side: .safari, kind: .createFolder, itemID: "$folder", parentID: "selected", title: "New"),
            Change(side: .safari, kind: .createBookmark, itemID: "$link", parentID: "$folder",
                   title: "New link", url: "https://example.com/new"),
        ], to: before)
        let after = try await adapter.snapshot(rootID: "selected")
        expectEqual(after.bookmarks.count, 2)
        expectEqual(after.bookmarks.first { $0.id == "original" }, before.bookmarks.first)
        let addedFolder = result.folders["$folder"]!
        _ = try await adapter.apply([Change(side: .safari, kind: .deleteFolder, itemID: addedFolder)], to: after)
        let restored = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), options: [], format: nil) as! Node
        expect(NSDictionary(dictionary: original).isEqual(to: restored))
        expectEqual((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue, 0o640)
    }
    func safariGuards() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Bookmarks.plist")
        try write(fixture(), to: file)
        let adapter = SafariBookmarks(file: file, backupDirectory: dir.appendingPathComponent("backups"), requireRunning: false)
        let before = try await adapter.snapshot(rootID: "selected")
        await expectAsyncThrows {
            try await adapter.apply([Change(side: .safari, kind: .deleteBookmark, itemID: "outside")], to: before)
        }
        var changed = fixture()
        changed["Concurrent"] = true
        try write(changed, to: file)
        await expectAsyncThrows {
            try await adapter.apply([Change(side: .safari, kind: .createFolder, itemID: "$f", parentID: "selected", title: "No")], to: before)
        }
        let current = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), options: [], format: nil) as! Node
        expect(NSDictionary(dictionary: changed).isEqual(to: current))
        var ambiguous = fixture()
        var top = ambiguous["Children"] as! [Node]
        var siblings = top[0]["Children"] as! [Node]
        siblings[1]["WebBookmarkUUID"] = "original"
        top[0]["Children"] = siblings; ambiguous["Children"] = top
        try write(ambiguous, to: file)
        await expectAsyncThrows { try await adapter.snapshot(rootID: "selected") }
    }
    func safariEmptyFolderWithoutChildren() async throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Bookmarks.plist")
        var root = fixture()
        var top = root["Children"] as! [Node]
        var folders = top[0]["Children"] as! [Node]
        folders.append(["WebBookmarkType": "WebBookmarkTypeList", "WebBookmarkUUID": "empty", "Title": "Empty"])
        top[0]["Children"] = folders; root["Children"] = top
        try write(root, to: file)
        let adapter = SafariBookmarks(file: file, backupDirectory: dir.appendingPathComponent("backups"), requireRunning: false)
        let before = try await adapter.snapshot(rootID: "empty")
        expect(before.bookmarks.isEmpty)
        let result = try await adapter.apply([
            Change(side: .safari, kind: .createBookmark, itemID: "$new", parentID: "empty",
                   title: "Added", url: "https://example.com"),
        ], to: before)
        expectEqual(result.bookmarks.count, 1)
        expectEqual(try await adapter.snapshot(rootID: "empty").bookmarks.count, 1)
        var malformed = root
        malformed["Children"] = "not an array"
        try write(malformed, to: file)
        await expectAsyncThrows { try await adapter.choices() }
    }
    func client() throws -> Linkwarden {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HTTPFixture.self]
        return try Linkwarden(server: "http://localhost", token: "fixture-token", session: URLSession(configuration: config))
    }
    func collection(count: Int) -> Node {
        ["id": 1, "name": "Root", "parentId": NSNull(), "ownerId": 7, "members": [],
         "updatedAt": "folder-v1", "_count": ["links": count]]
    }
    func link(_ id: Int) -> Node {
        ["id": id, "collectionId": 1, "name": "Link \(id)", "url": "https://example.com/\(id)",
         "type": "url", "updatedAt": "link-v1"]
    }
    func remotePagination() async throws {
        let root = collection(count: 2), first = link(10), second = link(9)
        HTTPFixture.handler = { request in
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token" else { throw SyncFailure("Missing authentication.") }
            switch request.url!.path {
            case "/api/v1/users/me": return (200, ["response": ["id": 7]])
            case "/api/v1/collections": return (200, ["response": [root]])
            case "/api/v1/search":
                let cursor = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "cursor" }?.value
                return cursor == nil ? (200, ["data": ["links": [first], "nextCursor": 10]])
                    : (200, ["data": ["links": [second], "nextCursor": NSNull()]])
            default: throw SyncFailure("Unexpected request.")
            }
        }
        let remote = try client()
        let value = try await remote.snapshot(rootID: "1")
        expectEqual(value.bookmarks.map(\.id), ["10", "9"])
        expectEqual(try await remote.snapshot(rootID: "1"), value)
    }
    func remoteIncomplete() async throws {
        let root = collection(count: 2), item = link(10)
        HTTPFixture.handler = { request in
            switch request.url!.path {
            case "/api/v1/users/me": return (200, ["response": ["id": 7]])
            case "/api/v1/collections": return (200, ["response": [root]])
            case "/api/v1/search": return (200, ["data": ["links": [item], "nextCursor": NSNull()]])
            default: return (401, ["response": "Denied"])
            }
        }
        await expectAsyncThrows { try await client().snapshot(rootID: "1") }
        let emptyRoot = collection(count: 0)
        var outside = collection(count: 1)
        outside["id"] = 2; outside["name"] = "Outside"
        HTTPFixture.handler = { request in
            switch request.url!.path {
            case "/api/v1/users/me": return (200, ["response": ["id": 7]])
            case "/api/v1/collections": return (200, ["response": [emptyRoot, outside]])
            case "/api/v1/search": return (200, ["data": []])
            default: throw SyncFailure("Unexpected request.")
            }
        }
        await expectAsyncThrows { try await client().snapshot(rootID: "1") }
        var moved = item
        moved["collectionId"] = 2
        HTTPFixture.handler = { request in
            switch request.url!.path {
            case "/api/v1/users/me": return (200, ["response": ["id": 7]])
            case "/api/v1/collections": return (200, ["response": [emptyRoot, outside]])
            case "/api/v1/search": return (200, ["data": ["links": [moved], "nextCursor": NSNull()]])
            default: throw SyncFailure("Unexpected request.")
            }
        }
        let complete = try await client().snapshot(rootID: "1")
        expect(complete.bookmarks.isEmpty)
        expect(complete.outsideBookmarkIDs.contains("10"))
        HTTPFixture.handler = { _ in (401, ["response": "Denied"]) }
        await expectAsyncThrows { try await client().snapshot(rootID: "1") }
    }
    func remoteWrites() async throws {
        let root = collection(count: 1), item = link(10)
        var created = false
        HTTPFixture.handler = { request in
            switch (request.httpMethod!, request.url!.path) {
            case ("GET", "/api/v1/users/me"): return (200, ["response": ["id": 7]])
            case ("GET", "/api/v1/collections"): return (200, ["response": [root]])
            case ("GET", "/api/v1/search"): return (200, ["data": ["links": [item], "nextCursor": NSNull()]])
            case ("GET", "/api/v1/links/10"): return (200, ["response": item])
            case ("DELETE", "/api/v1/links/10"): return (403, ["response": "Denied"])
            case ("POST", "/api/v1/links"):
                guard request.value(forHTTPHeaderField: "Content-Type") == "application/json" else { throw SyncFailure("Wrong content type.") }
                created = true
                return (200, ["response": ["id": 11]])
            default: throw SyncFailure("Unexpected request.")
            }
        }
        let remote = try client()
        let value = try await remote.snapshot(rootID: "1")
        let ids = try await remote.apply([Change(side: .linkwarden, kind: .createBookmark, itemID: "$new",
                                                parentID: "1", title: "New", url: "https://example.com/new")], to: value)
        expect(created); expectEqual(ids.bookmarks["$new"], "11")
        await expectAsyncThrows {
            try await remote.apply([Change(side: .linkwarden, kind: .deleteBookmark, itemID: "10")], to: value)
        }
        await expectAsyncThrows {
            try await remote.apply([Change(side: .linkwarden, kind: .deleteFolder, itemID: "1")], to: value)
        }
    }
}
