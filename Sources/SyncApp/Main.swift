import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var observation: AnyCancellable?
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuGlyph.image(.normal)
        refreshMenu()
        observation = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshMenu() }
        }
        if !model.configuration.hasLaunched || ProcessInfo.processInfo.arguments.contains("--show-settings") {
            model.configuration.hasLaunched = true
            showSettings(activate: false)
        }
    }
    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, symbol: String? = nil, action: Selector?,
                     key: String = "", enabled: Bool = true) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self; entry.isEnabled = enabled
        if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(entry)
        return entry
    }
    private func statusHeader(_ menu: NSMenu) {
        let state = model.health
        let title = NSMutableAttributedString(string: "● ", attributes: [
            .foregroundColor: state.color, .font: NSFont.systemFont(ofSize: 11)])
        title.append(NSAttributedString(string: state.label, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)]))
        var detail = model.status
        if let date = model.configuration.lastSuccess {
            detail += "\nLast synced \(date.formatted(.relative(presentation: .named)))"
        }
        title.append(NSAttributedString(string: "\n" + detail, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor]))
        let entry = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        entry.attributedTitle = title
        entry.isEnabled = false
        menu.addItem(entry)
    }
    private func refreshMenu() {
        guard item != nil else { return }
        let state = model.health
        item.button?.image = state.menuImage
        item.button?.toolTip = "Marksman — \(model.status)"
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusHeader(menu)
        if model.lastError != nil {
            add(menu, "Show Error Details…", symbol: "exclamationmark.triangle", action: #selector(openSettings))
        }
        if model.preview != nil {
            add(menu, "Review Preview…", symbol: "list.bullet.rectangle", action: #selector(openSettings))
        }
        menu.addItem(.separator())
        let ready = !model.busy && model.configuration.approvedKey == model.configuration.pairKey
        add(menu, model.busy ? "Syncing…" : "Sync Now", symbol: "arrow.triangle.2.circlepath",
            action: #selector(syncNow), key: "r", enabled: ready)
        add(menu, model.configuration.enabled ? "Pause Syncing" : "Resume Syncing",
            symbol: model.configuration.enabled ? "pause.circle" : "play.circle",
            action: #selector(togglePause), enabled: ready)
        menu.addItem(.separator())
        add(menu, "Settings…", symbol: "gearshape", action: #selector(openSettings), key: ",")
        add(menu, "Quit Marksman", symbol: "power", action: #selector(quit), key: "q", enabled: !model.busy)
        item.menu = menu
    }
    @objc private func syncNow() { model.syncNow() }
    @objc private func togglePause() { model.togglePause() }
    @objc private func openSettings() { showSettings(activate: true) }
    private func showSettings(activate: Bool) {
        if window == nil {
            let value = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 820),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                 backing: .buffered, defer: false)
            value.title = "Marksman Settings"
            value.contentView = NSHostingView(rootView: SettingsView(model: model))
            value.minSize = NSSize(width: 640, height: 640)
            value.isReleasedWhenClosed = false
            value.setFrameAutosaveName("SafariLinkwardenSync.Settings")
            value.center()
            window = value
        }
        if activate {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else { window?.orderFront(nil) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--render-screenshots"), flag + 1 < arguments.count {
            // Before AppDelegate exists, so no real model, status item or sync is created.
            app.setActivationPolicy(.prohibited)
            do {
                try Screenshots.render(to: URL(fileURLWithPath: arguments[flag + 1]))
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
