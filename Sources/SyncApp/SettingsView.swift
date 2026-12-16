import AppKit
import SwiftUI
import SyncCore

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Form {
                if let error = model.lastError {
                    Section { Callout(symbol: "exclamationmark.triangle.fill", tint: .red, text: error) }
                }
                connection
                folderPair
                schedule
                Section {
                    HStack {
                        Button {
                            model.generatePreview()
                        } label: {
                            Label("Generate Preview", systemImage: "doc.text.magnifyingglass")
                        }
                        .disabled(model.configuration.safariRoot.isEmpty || model.configuration.remoteRoot.isEmpty
                                  || !model.tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if model.busy { ProgressView().controlSize(.small).padding(.leading, 4) }
                        Spacer()
                        if let date = model.configuration.lastSuccess {
                            Label("Last synced \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if model.preview == nil {
                        Text("No changes are made until a preview is approved. Known small deletions then sync automatically; folder deletions, large batches, and missing history require review.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } header: { Text("Preview") }
                if let preview = model.preview { previewSection(preview) }
                Section {
                    Callout(symbol: "info.circle", tint: .secondary,
                            text: "Safari uses an undocumented plist interface. Backups and stale-write checks reduce risk but cannot eliminate concurrent-write races. Safari's iCloud sync carries changes to your other devices.")
                    HStack {
                        Button {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        } label: { Label("Full Disk Access Settings", systemImage: "lock.shield") }
                        Button {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: StateStore.defaultDirectory.path)
                        } label: { Label("Show Local Data & Backups", systemImage: "folder") }
                    }
                    .buttonStyle(.link).font(.callout)
                } header: { Text("About") }
            }
            .formStyle(.grouped)
            .disabled(model.busy)
        }
        .frame(minWidth: 640, minHeight: 640)
    }

    private var header: some View {
        let health = model.health
        return HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Marksman").font(.title2.weight(.semibold))
                    Text("Safari ↔ Linkwarden bookmark sync").font(.callout).foregroundStyle(.secondary)
                }
                Text(model.status).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2).textSelection(.enabled)
            }
            Spacer(minLength: 12)
            Label(health.label, systemImage: health.symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(health.swiftUIColor)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(health.swiftUIColor.opacity(0.14), in: Capsule())
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(.bar)
    }

    private var connection: some View {
        Section {
            TextField(text: $model.configuration.server, prompt: Text("https://links.example.com")) {
                Label("Server", systemImage: "server.rack")
            }
            SecureField(text: $model.tokenDraft, prompt: Text("Paste a new token to replace the saved one")) {
                Label("Access token", systemImage: "key")
            }
            .onChange(of: model.tokenDraft) { _ in model.credentialsEdited() }
            HStack {
                Text("The token is stored only in your Keychain.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { model.refreshFolders() } label: {
                    Label("Connect & Refresh Folders", systemImage: "arrow.clockwise")
                }
            }
        } header: { Text("Linkwarden Connection") }
    }

    private var folderPair: some View {
        Section {
            Picker(selection: $model.configuration.safariRoot) {
                Text("Select a folder").tag("")
                ForEach(model.safariChoices) { Text($0.path).tag($0.id) }
            } label: { Label("Safari folder", systemImage: "safari") }
            Picker(selection: $model.configuration.remoteRoot) {
                Text("Select a collection").tag("")
                ForEach(model.remoteChoices) { Text($0.path).tag($0.id) }
            } label: { Label("Linkwarden collection", systemImage: "rectangle.stack") }
        } header: {
            Text("Folder Pair")
        } footer: {
            Text("Subfolders are included. Changing the connection or folder pair turns syncing off until a new preview is approved.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var schedule: some View {
        Section {
            LabeledContent {
                HStack(spacing: 6) {
                    TextField("", value: $model.configuration.intervalMinutes, format: .number)
                        .labelsHidden().multilineTextAlignment(.trailing).frame(width: 56)
                    Stepper("", value: $model.configuration.intervalMinutes, in: 1...1440, step: 5).labelsHidden()
                    Text("minutes").foregroundStyle(.secondary)
                }
            } label: { Label("Sync every", systemImage: "timer") }
            Toggle(isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin)) {
                Label("Launch at login", systemImage: "power")
            }
        } header: { Text("Schedule") }
    }

    private func previewSection(_ plan: SyncPlan) -> some View {
        let adds = plan.changes.filter { !$0.isDeletion }.count
        let deletes = plan.changes.filter(\.isDeletion).count
        return Section {
            HStack(spacing: 8) {
                Chip(text: "+\(adds) added", tint: .green)
                Chip(text: "−\(deletes) deleted", tint: deletes > 0 ? .red : .secondary)
                Spacer()
            }
            if plan.bootstrap {
                Callout(symbol: "arrow.triangle.merge", tint: .blue,
                        text: "Initial/recovery merge: nothing will be deleted. Existing titles and metadata stay unchanged.")
            }
            if plan.largeDeletion {
                Callout(symbol: "exclamationmark.triangle.fill", tint: .orange,
                        text: "Folder or large-batch deletion: approval applies to this run only.")
            }
            if plan.changes.isEmpty {
                Text("Both sides already match.").foregroundStyle(.secondary)
            }
            ForEach(plan.changes) { change in changeRow(change, in: plan) }
            VStack(alignment: .leading, spacing: 10) {
                Text("Approval performs these changes and enables unattended sync, including unambiguous small deletions. Conflicts pause syncing; existing folder renames/moves and bookmark edits stay local.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button { model.approvePreview() } label: {
                        Label("Approve & Enable Sync", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
        } header: { Text("Pending Changes") }
    }

    private func changeRow(_ change: Change, in plan: SyncPlan) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol(change.kind))
                .foregroundStyle(change.isDeletion ? Color.red : Color.green)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(change.title.isEmpty ? "Untitled" : change.title).fontWeight(.medium)
                    Text(change.side == .safari ? "Safari" : "Linkwarden")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Text("\(label(change.kind)) · \(destination(change, in: plan))")
                    .font(.caption).foregroundStyle(.secondary)
                if change.kind == .deleteFolder {
                    let source = change.side == .safari ? plan.safari : plan.linkwarden
                    let tree = source.subtree(change.itemID)
                    Text("Removes \(source.bookmarks.filter { tree.contains($0.parentID) }.count) bookmarks and \(max(0, tree.count - 1)) nested folders.")
                        .font(.caption).foregroundStyle(.red)
                }
                if let url = change.url {
                    Text(url).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 2)
    }
    private func symbol(_ kind: ChangeKind) -> String {
        switch kind {
        case .createFolder: return "folder.badge.plus"
        case .createBookmark: return "bookmark"
        case .deleteFolder: return "folder.badge.minus"
        case .deleteBookmark: return "bookmark.slash"
        }
    }
    private func label(_ kind: ChangeKind) -> String {
        switch kind {
        case .createFolder: return "Create folder"
        case .createBookmark: return "Create bookmark"
        case .deleteFolder: return "Delete folder and its contents"
        case .deleteBookmark: return "Delete bookmark"
        }
    }
    private func destination(_ change: Change, in plan: SyncPlan) -> String {
        let snapshot = change.side == .safari ? plan.safari : plan.linkwarden
        var folders = Dictionary(uniqueKeysWithValues: snapshot.folders.map { ($0.id, $0) })
        for item in plan.changes where item.side == change.side && item.kind == .createFolder {
            folders[item.itemID] = SyncFolder(id: item.itemID, parentID: item.parentID, name: item.title)
        }
        var current = change.parentID ?? snapshot.folders.first { $0.id == change.itemID }?.parentID
            ?? snapshot.bookmarks.first { $0.id == change.itemID }?.parentID
        var parts: [String] = []
        var seen = Set<String>()
        while let id = current, let folder = folders[id], seen.insert(id).inserted {
            parts.insert(folder.name, at: 0); current = folder.parentID
        }
        return parts.isEmpty ? "top level" : parts.joined(separator: " › ")
    }
}

private struct Callout: View {
    let symbol: String
    let tint: Color
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct Chip: View {
    let text: String
    let tint: Color
    var body: some View {
        Text(text).font(.callout.weight(.semibold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
    }
}
