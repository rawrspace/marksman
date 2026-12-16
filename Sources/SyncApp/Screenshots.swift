import AppKit
import SwiftUI
import SyncCore

/// `Marksman --render-screenshots <dir>` renders README images from sample data.
/// It uses a throwaway settings folder and never touches real settings, Keychain or bookmarks.
@MainActor
enum Screenshots {
    static func render(to output: URL) throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        // Overlay scrollbars for this process only (argument domain is never saved).
        UserDefaults.standard.setVolatileDomain(["AppleShowScrollBars": "WhenScrolling"], forName: UserDefaults.argumentDomain)
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarksmanScreenshots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }

        let active = demoModel(directory: scratch.appendingPathComponent("active"))
        try capture(SettingsView(model: active), size: NSSize(width: 720, height: 880),
                    to: output.appendingPathComponent("settings.png"))

        let review = demoModel(directory: scratch.appendingPathComponent("review"))
        review.configuration.enabled = false
        review.preview = demoPlan(key: review.configuration.pairKey)
        review.status = "Preview ready for review."
        try capture(SettingsView(model: review), size: NSSize(width: 720, height: 1330),
                    to: output.appendingPathComponent("preview.png"))

        try capture(GlyphStrip(), size: NSSize(width: 520, height: 64),
                    to: output.appendingPathComponent("menu-bar-states.png"))
    }

    private static func demoModel(directory: URL) -> AppModel {
        let model = AppModel(directory: directory, automatic: false)
        // Set in steps: changing the server clears collections, and changing the pair resets approval.
        model.configuration.server = "https://links.example.com"
        model.safariChoices = [
            FolderChoice(id: "s-fav", path: "Favorites"),
            FolderChoice(id: "s-homelab", path: "Bookmarks Menu / Homelab"),
        ]
        model.remoteChoices = [
            FolderChoice(id: "r-unsorted", path: "Unorganized"),
            FolderChoice(id: "r-homelab", path: "Homelab"),
        ]
        model.configuration.accountID = "1"
        model.configuration.safariRoot = "s-homelab"
        model.configuration.remoteRoot = "r-homelab"
        model.configuration.approvedKey = model.configuration.pairKey
        model.configuration.enabled = true
        model.configuration.lastSuccess = Date().addingTimeInterval(-12 * 60)
        model.status = "Up to date - automatic sync enabled."
        model.lastError = nil
        return model
    }

    private static func demoPlan(key: String) -> SyncPlan {
        let safari = Snapshot(rootID: "s-homelab", folders: [
            SyncFolder(id: "s-homelab", parentID: nil, name: "Homelab"),
            SyncFolder(id: "s-media", parentID: "s-homelab", name: "Media"),
        ], bookmarks: [
            SyncBookmark(id: "s-router", parentID: "s-homelab", title: "Old router admin", url: "http://192.168.1.1/"),
        ])
        let linkwarden = Snapshot(rootID: "r-homelab", folders: [
            SyncFolder(id: "r-homelab", parentID: nil, name: "Homelab"),
        ], bookmarks: [])
        let changes = [
            Change(side: .linkwarden, kind: .createFolder, itemID: "$new-folder-s-media", parentID: "r-homelab", title: "Media"),
            Change(side: .linkwarden, kind: .createBookmark, itemID: "$new-link-1", parentID: "$new-folder-s-media",
                   title: "Jellyfin", url: "https://jellyfin.example.com/"),
            Change(side: .linkwarden, kind: .createBookmark, itemID: "$new-link-2", parentID: "r-homelab",
                   title: "Grafana", url: "https://grafana.example.com/d/home"),
            Change(side: .safari, kind: .createBookmark, itemID: "$new-link-3", parentID: "s-homelab",
                   title: "Proxmox VE", url: "https://pve.example.com:8006/"),
            Change(side: .safari, kind: .deleteBookmark, itemID: "s-router", title: "Old router admin",
                   url: "http://192.168.1.1/"),
        ]
        return SyncPlan(key: key, safari: safari, linkwarden: linkwarden, changes: changes,
                        folderPairs: [], bookmarkPairs: [], bootstrap: false, largeDeletion: false,
                        expectedBaseline: nil)
    }

    private static func capture<V: View>(_ view: V, size: NSSize, to url: URL) throws {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw SyncFailure("Could not capture \(url.lastPathComponent).")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        window.orderOut(nil)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw SyncFailure("Could not encode \(url.lastPathComponent).")
        }
        try png.write(to: url)
    }
}

/// The menu bar glyph in each state, on light and dark menu bar backgrounds.
private struct GlyphStrip: View {
    private let items: [(String, NSImage)] = [
        ("Sync on", Health.active.menuImage),
        ("Review", Health.needsReview.menuImage),
        ("Paused", Health.paused.menuImage),
        ("Syncing", Health.syncing.menuImage),
        ("Error", Health.error.menuImage),
    ]
    var body: some View {
        HStack(spacing: 0) {
            bar(dark: false)
            bar(dark: true)
        }
    }
    private func bar(dark: Bool) -> some View {
        HStack(spacing: 18) {
            ForEach(items.indices, id: \.self) { index in
                VStack(spacing: 4) {
                    Image(nsImage: items[index].1)
                        .renderingMode(.template)
                        .resizable().frame(width: 18, height: 18)
                    Text(items[index].0).font(.system(size: 9))
                }
            }
        }
        .foregroundStyle(dark ? Color.white : Color.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dark ? Color(white: 0.16) : Color(white: 0.93))
    }
}
