import Foundation

private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

public actor Linkwarden: BookmarkAdapter {
    private let base: URL
    private let token: String
    private let session: URLSession
    private var userID: String?
    public init(server: String, token: String, session: URLSession? = nil) throws {
        guard let url = URL(string: server.trimmingCharacters(in: .whitespacesAndNewlines)),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.scheme == "https" || (parts.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)) else {
            throw SyncFailure("Enter an HTTPS Linkwarden server address (HTTP is allowed only for localhost).")
        }
        let cleanedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedToken.isEmpty, !cleanedToken.contains("\n"), !cleanedToken.contains("\r") else {
            throw SyncFailure("Enter a valid Linkwarden access token.")
        }
        self.base = url; self.token = cleanedToken
        if let session { self.session = session }
        else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            config.httpCookieAcceptPolicy = .never
            config.httpShouldSetCookies = false
            self.session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        }
    }
    private func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> [String: Any] {
        var components = URLComponents(url: base.appendingPathComponent("api/v1/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw SyncFailure("Linkwarden could not be reached. Check the connection and server address.") }
        guard let http = response as? HTTPURLResponse else { throw SyncFailure("Linkwarden returned an invalid response.") }
        guard (200..<300).contains(http.statusCode) else {
            if [401, 403].contains(http.statusCode) { throw SyncFailure("Linkwarden denied access. Check the token and collection permissions.") }
            if (300..<400).contains(http.statusCode) { throw SyncFailure("Linkwarden redirected the request. Enter the final HTTPS server address.") }
            throw SyncFailure("Linkwarden returned HTTP \(http.statusCode). No failed read is treated as an empty library.")
        }
        if data.isEmpty && method == "DELETE" { return [:] }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SyncFailure("Linkwarden returned malformed JSON. Sync was stopped.")
        }
        return json
    }
    private func id(_ value: Any?) throws -> String {
        guard let number = value as? NSNumber, number.intValue > 0 else { throw SyncFailure("Linkwarden returned an invalid numeric ID.") }
        return number.stringValue
    }
    private func number(_ id: String) throws -> Int {
        guard let value = Int(id), value > 0 else { throw SyncFailure("A Linkwarden target ID is invalid.") }
        return value
    }
    public func accountID() async throws -> String {
        if let userID { return userID }
        let json = try await request("GET", "users/me")
        guard let user = json["response"] as? [String: Any] else { throw SyncFailure("Cannot verify the Linkwarden account.") }
        let value = try id(user["id"])
        userID = value
        return value
    }
    private func collections() async throws -> [[String: Any]] {
        let json = try await request("GET", "collections")
        guard let values = json["response"] as? [[String: Any]] else { throw SyncFailure("Linkwarden returned an incomplete collection list.") }
        let identifiers = try values.map { try id($0["id"]) }
        guard Set(identifiers).count == identifiers.count else { throw SyncFailure("Linkwarden returned duplicate collection IDs.") }
        return values
    }
    private func writable(_ collection: [String: Any], user: String) -> Bool {
        if (try? id(collection["ownerId"])) == user { return true }
        return (collection["members"] as? [[String: Any]] ?? []).contains {
            (try? id($0["userId"])) == user && $0["canCreate"] as? Bool == true && $0["canDelete"] as? Bool == true
        }
    }
    private func folder(_ raw: [String: Any]) throws -> SyncFolder {
        guard let name = raw["name"] as? String else { throw SyncFailure("A Linkwarden collection has no name.") }
        return try SyncFolder(id: id(raw["id"]), parentID: raw["parentId"] is NSNull || raw["parentId"] == nil
                              ? nil : id(raw["parentId"]), name: name, contentStamp: raw["updatedAt"] as? String ?? "")
    }
    public func choices() async throws -> [FolderChoice] {
        let user = try await accountID()
        let values = try await collections()
        let allowed = Set(try values.filter { writable($0, user: user) }.map { try id($0["id"]) })
        return try folderChoices(values.map { try folder($0) }).filter { allowed.contains($0.id) }
    }
    private func bookmark(_ raw: [String: Any]) throws -> SyncBookmark {
        let stamp: String
        if let date = raw["updatedAt"] as? String { stamp = date }
        else {
            var content: [String: Any] = [:]
            for key in ["name", "url", "description", "tags", "collectionId"] { content[key] = raw[key] }
            stamp = digest(try JSONSerialization.data(withJSONObject: content, options: .sortedKeys))
        }
        return try SyncBookmark(id: id(raw["id"]), parentID: id(raw["collectionId"]),
                                title: raw["name"] as? String ?? "", url: raw["url"] as? String ?? "",
                                contentStamp: stamp, supported: (raw["type"] as? String ?? "url") == "url")
    }
    public func snapshot(rootID: String) async throws -> Snapshot {
        let user = try await accountID()
        let rawFolders = try await collections()
        let allFolders = try rawFolders.map { try folder($0) }
        guard let root = allFolders.first(where: { $0.id == rootID }) else {
            throw SyncFailure("The selected Linkwarden root no longer exists. Reselect it; sync is paused.")
        }
        var selected = Set([rootID])
        var changed = true
        while changed {
            let count = selected.count
            for item in allFolders where item.parentID.map(selected.contains) == true { selected.insert(item.id) }
            changed = count != selected.count
        }
        let scopedRaw = try rawFolders.filter { selected.contains(try id($0["id"])) }
        guard scopedRaw.allSatisfy({ writable($0, user: user) }) else {
            throw SyncFailure("The selected tree includes a collection without create/delete permissions.")
        }
        var allLinks: [[String: Any]] = []
        var cursor: String?
        var seenCursors = Set<String>()
        repeat {
            var query = [URLQueryItem(name: "searchQueryString", value: "")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let json = try await request("GET", "search", query: query)
            if let empty = json["data"] as? [Any], empty.isEmpty, cursor == nil { break }
            guard let page = json["data"] as? [String: Any],
                  let links = page["links"] as? [[String: Any]] else {
                throw SyncFailure("Linkwarden search returned an incomplete page.")
            }
            allLinks.append(contentsOf: links)
            if let next = page["nextCursor"] as? NSNumber {
                cursor = next.stringValue
                guard !links.isEmpty, seenCursors.insert(cursor!).inserted else { throw SyncFailure("Linkwarden pagination repeated or stopped early.") }
            } else if page["nextCursor"] == nil || page["nextCursor"] is NSNull { cursor = nil }
            else { throw SyncFailure("Linkwarden returned an invalid search cursor.") }
        } while cursor != nil
        let linkIDs = try allLinks.map { try id($0["id"]) }
        guard Set(linkIDs).count == linkIDs.count else { throw SyncFailure("Linkwarden changed during pagination. Retry with a fresh preview.") }
        let allBookmarks = try allLinks.map { try bookmark($0) }
        let links = allBookmarks.filter { selected.contains($0.parentID) }
        // Missing outside-scope index entries could disguise a move as a deletion.
        for raw in rawFolders {
            let collectionID = try id(raw["id"])
            guard let expected = (raw["_count"] as? [String: Any])?["links"] as? Int,
                  allBookmarks.filter({ $0.parentID == collectionID }).count == expected else {
                throw SyncFailure("Linkwarden's search results do not match its collection counts. Wait for indexing or concurrent changes to finish, then retry. No deletions were inferred.")
            }
        }
        var folders = allFolders.filter { selected.contains($0.id) }
        folders[folders.firstIndex(where: { $0.id == root.id })!].parentID = nil
        var result = Snapshot(rootID: rootID, folders: folders.sorted { $0.id < $1.id },
                              bookmarks: links.sorted { $0.id < $1.id },
                              outsideFolderIDs: Set(allFolders.map(\.id)).subtracting(selected),
                              outsideBookmarkIDs: Set(linkIDs).subtracting(links.map(\.id)))
        // Sets have no stable JSON order; revisions cover a sorted representation.
        result.revision = digest(try encoded([try encoded(result.folders), try encoded(result.bookmarks),
                                             try encoded(result.outsideFolderIDs.sorted()), try encoded(result.outsideBookmarkIDs.sorted())]))
        return try result.validated()
    }
    public func apply(_ changes: [Change], to snapshot: Snapshot) async throws -> AppliedIDs {
        guard !changes.isEmpty else { return AppliedIDs() }
        guard try await self.snapshot(rootID: snapshot.rootID) == snapshot else {
            throw SyncFailure("Linkwarden changed since the preview. No Linkwarden writes were made.")
        }
        var result = AppliedIDs()
        var folders = Set(snapshot.folders.map(\.id))
        let links = Set(snapshot.bookmarks.map(\.id))
        for change in changes {
            let parent = change.parentID.map { result.folders[$0] ?? $0 }
            switch change.kind {
            case .createFolder, .createBookmark:
                guard let parent, folders.contains(parent) else { throw SyncFailure("A creation targets a collection outside the scope.") }
                let path: String
                let body: [String: Any]
                if change.kind == .createFolder {
                    path = "collections"; body = ["name": change.title, "parentId": try number(parent)]
                } else {
                    guard let url = change.url, SyncBookmark(id: "", parentID: "", title: "", url: url).isWebLink else {
                        throw SyncFailure("Only HTTP/HTTPS bookmark creation is allowed.")
                    }
                    path = "links"; body = ["name": change.title, "url": url, "collection": ["id": try number(parent)], "tags": []]
                }
                let response = try await request("POST", path, body: body)
                guard let item = response["response"] as? [String: Any] else { throw SyncFailure("Linkwarden did not confirm creation. Preview again before retrying.") }
                let newID = try id(item["id"])
                if change.kind == .createFolder { result.folders[change.itemID] = newID; folders.insert(newID) }
                else { result.bookmarks[change.itemID] = newID }
            case .deleteBookmark:
                guard links.contains(change.itemID), let old = snapshot.bookmarks.first(where: { $0.id == change.itemID }), old.isWebLink else {
                    throw SyncFailure("Refusing deletion outside the selected web bookmarks.")
                }
                let json = try await request("GET", "links/\(try number(change.itemID))")
                guard let raw = json["response"] as? [String: Any], try bookmark(raw) == old else {
                    throw SyncFailure("A Linkwarden deletion target changed. Preview again.")
                }
                _ = try await request("DELETE", "links/\(try number(change.itemID))")
            case .deleteFolder:
                guard folders.contains(change.itemID), change.itemID != snapshot.rootID else { throw SyncFailure("Refusing to delete the selected collection root.") }
                let current = try await self.snapshot(rootID: snapshot.rootID)
                let tree = snapshot.subtree(change.itemID)
                let actual = current.subtree(change.itemID)
                guard tree == actual,
                      current.folders.filter({ actual.contains($0.id) }) == snapshot.folders.filter({ tree.contains($0.id) }),
                      current.bookmarks.filter({ actual.contains($0.parentID) }) == snapshot.bookmarks.filter({ tree.contains($0.parentID) }),
                      current.bookmarks.filter({ actual.contains($0.parentID) }).allSatisfy(\.isWebLink) else {
                    throw SyncFailure("A collection deletion conflicts with changed or protected contents.")
                }
                _ = try await request("DELETE", "collections/\(try number(change.itemID))")
            }
        }
        return result
    }
}
