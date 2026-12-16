# Marksman

Safari ↔ Linkwarden bookmark sync.

A personal macOS menu-bar app that syncs one Safari folder tree with one
Linkwarden collection tree. It starts disabled and never writes bookmarks
until you approve a preview.

## Build and run

Requires macOS 13 or later and Apple's Command Line Tools (`swift`).
No paid developer membership, external packages, or full Xcode installation
are required.

```sh
make test
make app
```

The locally signed app is `dist.noindex/Marksman.app`. Move it to
`~/Applications` or `/Applications` before enabling launch at login or granting
privacy permissions, then open it yourself. Its bookmark-circle icon is in the
menu bar; Settings appears on first launch.

1. In System Settings > Privacy & Security > Full Disk Access, add the app.
   **Quit and reopen the app after granting access.** Ad-hoc-signed rebuilds may
   require granting access again.
2. In Settings, enter your Linkwarden HTTPS server address and access token.
   Choose **Connect & Refresh Folders**. The token is stored only in Keychain.
3. Select a Safari root and writable Linkwarden collection. Descendants and
   empty folders are included. Keep Safari open during writes.
4. Generate a preview, review the additions/deletions, then approve it to enable
   syncing. The default interval is hourly; wake/reconnection and Sync Now also
   trigger runs. Pause and errors stop background writes.

Do not paste tokens into source, a shell command, or chat. Launch at login is
opt-in and may need approval in System Settings > General > Login Items.

## Synchronization and safety

The first sync merges missing HTTP/HTTPS links and folders without deleting
anything. A small durable local store then remembers Safari UUID/Linkwarden ID
pairings and each side's last confirmed state. Later, an unambiguous deletion
can propagate instead of resurrecting a removed bookmark.

- Exact URLs match within corresponding folders. Existing titles, metadata,
  duplicates, and folder renames/moves are not overwritten.
- Conflicting edits/moves, ambiguous sibling names, missing roots, or incomplete
  reads pause syncing. Known moves outside the scope also pause it.
- Folder deletions and deletion batches exceeding 20% of either affected target
  tree (or over 1,000 items) require another preview approval. The approval is for
  that run and includes nested contents of deleted folders.
- Missing/corrupt history requires a fresh, non-deleting merge preview.
- API pagination must finish, and search results must match counts across all
  returned collections, including those outside the selected tree. This avoids
  mistaking an unindexed out-of-scope move for deletion. Indexing lag can pause
  sync; retry once indexing catches up.
- Safari changes are one backed-up, verified batch with a fresh byte comparison
  before atomic replacement. Only the selected tree is edited; unknown plist
  fields are preserved. The latest 20 backups are retained.
- Failed/partial runs do not advance history. Retry with a fresh preview rather
  than restoring an old whole-library backup over newer changes.

Safari's plist is **undocumented**. These checks reduce risk but cannot eliminate
a concurrent-write race with Safari/iCloud. Local reload and restart were tested;
**cross-device iCloud propagation remains unverified**. This is a personal,
experimental app, not an Apple-supported integration.

Local settings, pair histories, and private backups are under
`~/Library/Application Support/SafariLinkwardenSync/`. Tokens are separate in
Keychain. No bookmark contents or credentials are logged.

## Development

`make test` runs the deterministic planner, disposable-plist, HTTP-fixture, and
persistent-state checks. The check runner intentionally uses only Swift and
Foundation because Command Line Tools do not include XCTest/Swift Testing.
It never contacts a real Linkwarden server or modifies live Safari bookmarks.

`swift run SyncCoreChecks --safari-readonly` additionally checks the actual Safari
plist format using read-only access and prints only an aggregate folder count.
Terminal access does not establish that the bundled app has privacy access.

Before using your real library, open the app and validate a disposable folder
pair on your own Linkwarden server: preview the merge, add links on both sides,
restart the app, then review a deletion of a previously paired test bookmark.
The bundled UI and real-server flow have not yet been exercised; cross-device
iCloud behavior remains an assumption, not a passed check.

Use `make app` after changes and **quit/reopen the running app** to use the new
binary. Building alone does not update a running process.

See [DESIGN.md](DESIGN.md) and [GLOSSARY.md](GLOSSARY.md). The earlier throwaway
probe is isolated on `prototype/safari-plist-feasibility`.
