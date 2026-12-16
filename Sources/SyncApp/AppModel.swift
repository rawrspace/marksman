import AppKit
import Combine
import Foundation
import Network
import Security
import ServiceManagement
import SyncCore

struct AppConfiguration: Codable {
    var server = ""
    var accountID = ""
    var safariRoot = ""
    var remoteRoot = ""
    var intervalMinutes = 60
    var enabled = false
    var approvedKey: String?
    var lastSuccess: Date?
    var hasLaunched = false
    var pairKey: String {
        StateStore.key(server: normalizedServer, account: accountID, safari: safariRoot, linkwarden: remoteRoot)
    }
    var normalizedServer: String {
        var value = server.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}

enum TokenStore {
    static let service = "Marksman"
    /// Service name used before the app was renamed; tokens are moved off it on first read.
    static let legacyService = "local.SafariLinkwardenSync"
    static func query(_ server: String, service: String = service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: server]
    }
    private static func lookup(_ server: String, service: String) -> String? {
        var request = query(server, service: service)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func read(server: String) throws -> String {
        if let token = lookup(server, service: service) { return token }
        if let token = lookup(server, service: legacyService) {
            // Migrate; drop the old item only once the new one is safely stored.
            if (try? save(token, server: server)) != nil {
                SecItemDelete(query(server, service: legacyService) as CFDictionary)
            }
            return token
        }
        throw SyncFailure("No readable access token is saved for this server. Enter one and choose Connect & Refresh Folders.")
    }
    static func save(_ token: String, server: String) throws {
        let data = Data(token.utf8)
        let status = SecItemUpdate(query(server) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(server)
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Marksman – Linkwarden token"
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw SyncFailure("The token could not be saved in Keychain.") }
        } else if status != errSecSuccess { throw SyncFailure("The Keychain token could not be updated.") }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var configuration: AppConfiguration {
        didSet {
            if oldValue.normalizedServer != configuration.normalizedServer {
                configuration.accountID = ""; configuration.remoteRoot = ""
                remoteChoices = []
            }
            if oldValue.pairKey != configuration.pairKey {
                configuration.enabled = false; configuration.approvedKey = nil
                preview = nil; session = nil
            }
            if configuration.intervalMinutes < 1 { configuration.enabled = false }
            saveConfiguration()
        }
    }
    @Published var tokenDraft = ""
    @Published var safariChoices: [FolderChoice] = []
    @Published var remoteChoices: [FolderChoice] = []
    @Published var preview: SyncPlan?
    @Published var busy = false
    @Published var status = "Disabled - configure a folder pair and approve a preview."
    @Published var lastError: String?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    private let directory: URL
    private let safari = SafariBookmarks()
    private let state: StateStore
    private var session: SyncSession?
    private var timer: Timer?
    private var lastAttempt = Date.distantPast
    private var wakeObserver: NSObjectProtocol?
    private let network = NWPathMonitor()
    private var previousNetwork: Bool?
    private var configurationReady = false
    private var canPersist = true

    /// `automatic: false` skips the timer, wake and network triggers (used for demo screenshots).
    init(directory: URL = StateStore.defaultDirectory, automatic: Bool = true) {
        self.directory = directory
        state = StateStore(directory: directory)
        let url = directory.appendingPathComponent("settings.json")
        configuration = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AppConfiguration.self, from: $0) } ?? AppConfiguration()
        configurationReady = true
        if configuration.enabled && configuration.approvedKey == configuration.pairKey {
            status = "Ready - automatic sync enabled."
        } else { configuration.enabled = false }
        guard automatic else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scheduledRun() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.runAutomatic() } }
        network.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let previous = self.previousNetwork
                self.previousNetwork = online
                if previous == false && online { self.runAutomatic() }
            }
        }
        network.start(queue: DispatchQueue(label: "SafariLinkwardenSync.network"))
    }
    private func saveConfiguration() {
        guard configurationReady else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(configuration)
            let file = directory.appendingPathComponent("settings.json")
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            canPersist = true
        } catch {
            canPersist = false
            lastError = "Settings could not be saved. Automatic writes are blocked; check the app's Application Support folder."
        }
    }
    func credentialsEdited() {
        configuration.enabled = false; configuration.approvedKey = nil
        preview = nil; session = nil
    }
    private func fail(_ error: Error) {
        configuration.enabled = false
        lastError = error.localizedDescription
        status = "Paused - needs attention."
    }
    func refreshFolders() {
        guard !busy else { return }
        busy = true; credentialsEdited(); lastError = nil
        Task {
            defer { busy = false }
            do {
                let server = configuration.normalizedServer
                let token: String
                if !tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = try Linkwarden(server: server, token: token)
                    try TokenStore.save(token, server: server)
                    tokenDraft = ""
                } else { token = try TokenStore.read(server: server) }
                let remote = try Linkwarden(server: server, token: token)
                configuration.accountID = try await remote.accountID()
                async let localFolders = safari.choices()
                async let serverFolders = remote.choices()
                safariChoices = try await localFolders
                remoteChoices = try await serverFolders
                if !safariChoices.contains(where: { $0.id == configuration.safariRoot }) { configuration.safariRoot = "" }
                if !remoteChoices.contains(where: { $0.id == configuration.remoteRoot }) { configuration.remoteRoot = "" }
                status = "Connected. Select both roots and generate a preview."
            } catch { fail(error) }
        }
    }
    private func makeSession() async throws -> SyncSession {
        saveConfiguration()
        guard canPersist else { throw SyncFailure("Settings are not writable. No bookmark changes were made.") }
        guard tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SyncFailure("Choose Connect & Refresh Folders to save and verify the edited token before generating a preview.")
        }
        guard configuration.intervalMinutes >= 1, !configuration.accountID.isEmpty,
              !configuration.safariRoot.isEmpty, !configuration.remoteRoot.isEmpty else {
            throw SyncFailure("Connect to Linkwarden, select both folder roots, and use an interval of at least one minute.")
        }
        let remote = try Linkwarden(server: configuration.normalizedServer,
                                    token: TokenStore.read(server: configuration.normalizedServer))
        guard try await remote.accountID() == configuration.accountID else {
            throw SyncFailure("The Linkwarden account changed. Connect again and approve a new preview.")
        }
        return SyncSession(safari: safari, remote: remote, state: state)
    }
    func generatePreview() {
        guard !busy else { return }
        busy = true; configuration.enabled = false; lastError = nil
        Task {
            defer { busy = false }
            do {
                let value = try await makeSession()
                let plan = try await value.preview(key: configuration.pairKey, safariRoot: configuration.safariRoot,
                                                   remoteRoot: configuration.remoteRoot)
                session = value; preview = plan
                status = plan.bootstrap ? "Review the initial/recovery merge before enabling sync." : "Preview ready for review."
            } catch { preview = nil; fail(error) }
        }
    }
    func approvePreview() {
        guard !busy, let plan = preview, let session, plan.key == configuration.pairKey else { return }
        saveConfiguration()
        guard canPersist else {
            fail(SyncFailure("Settings are not writable. No bookmark changes were made."))
            return
        }
        busy = true; lastError = nil
        Task {
            defer { busy = false }
            do {
                let result = try await session.execute(plan, approved: true)
                configuration.lastSuccess = result.confirmedAt
                configuration.approvedKey = configuration.pairKey; configuration.enabled = true
                preview = nil; lastAttempt = Date()
                status = "Up to date - automatic sync enabled."
            } catch { preview = nil; fail(error) }
        }
    }
    func syncNow() {
        guard !busy else { return }
        guard configuration.approvedKey == configuration.pairKey else {
            status = "Approve a preview in Settings before syncing."; return
        }
        run()
    }
    private func run() {
        busy = true; lastError = nil; status = "Syncing..."; lastAttempt = Date()
        Task {
            defer { busy = false }
            do {
                let value = try await makeSession()
                let plan = try await value.preview(key: configuration.pairKey, safariRoot: configuration.safariRoot,
                                                   remoteRoot: configuration.remoteRoot)
                if plan.needsApproval {
                    session = value; preview = plan; configuration.enabled = false
                    status = "Paused - preview approval required in Settings."
                    return
                }
                let result = try await value.execute(plan, approved: false)
                configuration.lastSuccess = result.confirmedAt
                status = configuration.enabled ? "Up to date - automatic sync enabled." : "Up to date - paused."
            } catch { fail(error) }
        }
    }
    private func scheduledRun() {
        if Date().timeIntervalSince(lastAttempt) >= Double(max(1, configuration.intervalMinutes)) * 60 { runAutomatic() }
    }
    private func runAutomatic() {
        guard !busy, canPersist, configuration.enabled, configuration.approvedKey == configuration.pairKey else { return }
        run()
    }
    func togglePause() {
        guard configuration.approvedKey == configuration.pairKey else { return }
        configuration.enabled.toggle()
        status = configuration.enabled ? "Automatic sync enabled." : "Paused."
    }
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                do { try SMAppService.mainApp.register() } catch {
                    // A registration left from an older install path (the app was renamed/moved)
                    // makes register() fail; clear it and retry once.
                    try? SMAppService.mainApp.unregister()
                    do { try SMAppService.mainApp.register() } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                        lastError = "Launch at login could not be turned on. Remove any old \"SafariLinkwardenSync\" or \"Marksman\" entry in System Settings > General > Login Items, then try again."
                        return
                    }
                }
            } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval {
                lastError = "Approve this app in System Settings > General > Login Items."
            }
        } catch { lastError = "Launch at login could not be changed: \(error.localizedDescription)" }
    }
}
