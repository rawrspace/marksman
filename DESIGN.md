# Personal Safari-Linkwarden Sync

## Goal and scope

A personal macOS menu-bar app periodically synchronizes a selected Safari bookmark
folder with a selected Linkwarden collection. Both locations include their
descendants and empty folders. Only one root pair is active at a time, and the
pair is configurable in Settings.

Safari and iCloud, not this app, transport bookmarks between Apple devices.
The app must operate without closing Safari or taking focus.

## Synchronization rules

- Add missing HTTP/HTTPS bookmarks and folders in both directions.
- Initially match exact saved URLs within corresponding folders, not across
  the whole tree, then retain bookmark associations using their IDs. Different
  schemes, queries, and fragments remain distinct.
- Leave existing duplicates, bookmark titles, and Linkwarden metadata alone.
  Copy the source title when creating a missing bookmark.
- With a trusted baseline, recognize disappearance of a previously paired item
  as a possible deletion, not a reason to recreate it automatically.
- If a paired bookmark disappears but exactly one unpaired copy with the same
  URL remains in the same folder (for example after Linkwarden deduplication),
  re-pair to that copy instead of deleting. Pause only when no such copy is
  free to claim.
- Do not propagate bookmark edits or changes to existing folder names and
  positions. Leave special entries such as Reading List, bookmarklets, and
  local-file bookmarks untouched.
- Never modify locations outside the selected scope.

Use an additive merge for the first sync or recovery without a trusted baseline.
After establishing the baseline, support deletion-aware sync for unambiguous
deletions whose surviving counterpart has not changed. A missing selected root
still pauses syncing rather than deleting the other tree.

Deletion versus an edit, move, or newly added descendant is a conflict, not an
unambiguous deletion. Do not automatically delete through such conflicts.
Conflicts pause the entire run; resolve them in Safari or Linkwarden and generate
a fresh preview. Require a new preview approval for every folder deletion, any
deletion batch exceeding 20% of the affected target tree, or over 1,000 items.
Count nested folders and bookmarks in cascade deletions. Approval applies to
that fresh plan only, not future bulk deletions.

## Persistent sync state

Keep local, on-disk state that survives app restarts: Safari UUID to Linkwarden
ID associations for bookmarks and folders, and the last confirmed state on
each side. Isolate that state by server, account, and selected root pair.

Compare complete current reads with this baseline to distinguish additions
from deletions. Creation timestamps do not establish deletion history.
Record confirmed outcomes without treating failed or interrupted operations
as completed.

If state is missing, corrupt, or unusable, disable deletion propagation and
return to preview and additive merge. Never interpret missing state as an
empty previously synchronized library.

## Folder correspondence

The selected roots correspond even if their names differ. Initially match
descendant folders by unique sibling names, creating missing folders as needed.
Stop and explain ambiguous matches rather than guessing.

Persist folder associations using Safari folder UUIDs and Linkwarden collection
IDs. While both folders remain inside the scope, renaming or moving either
folder does not break their association or propagate that organizational edit.
New bookmarks and descendant folders continue to merge through the association.

## Setup and operation

Settings provides the Linkwarden server address, access-token entry, folder and
collection selection, sync interval, and optional launch at login. Enter the
token locally and store it in macOS Keychain, never in source, logs, or plaintext
configuration.

Before enabling a new or changed root pair, require approval of a preview showing
proposed additions in both directions and any warnings. Changing the selection
does not delete data from the previous locations.

Default to hourly syncing, with a configurable interval, manual Sync Now, and
sync after wake or network reconnection. Serialize runs so they cannot overlap.
The menu shows status, last successful sync, Sync Now, Pause, Settings, and
readable errors. Successful background runs stay quiet.

Do not treat failed, unauthorized, or incomplete reads as empty libraries.
Pause on missing roots, ambiguous folder matches, or unusable saved mappings.
Do not silently select replacement roots.

## Safari feasibility gate

The initial implementation gate was a backed-up experiment with disposable
bookmarks on this Mac. Local background modification and restart persistence
passed, as recorded below. The user authorized full-app development assuming
iCloud propagation works; cross-device propagation remains unverified.
Community tools edit an undocumented Safari plist; their code does not
establish that the approach is safe on this system.

Start with read-only checks of local field structure and the build environment,
without displaying bookmark URLs or titles. Live writes and settings changes
require separate approval of the concrete test.

The integration validation criteria are:

- Preservation of existing data, unknown plist fields, and unrelated folders.
- Persistence after Safari reload and restart.
- iCloud propagation in both directions.
- Operation without closing Safari or taking focus.
- Behavior when Safari or iCloud changes data concurrently.
- Recognition of additions and deletions against persistent state, including
  interrupted runs, missing state, and conflicting changes, using disposable
  data before any live deletions are enabled.

Use bounded local backups, validate output before writing, and avoid blind
overwrites of stale snapshots. Such safeguards reduce risk but cannot guarantee
correctness against undocumented Safari behavior. If acceptable background
operation cannot be demonstrated, stop and revisit the integration approach.

## Local installation

This app is not intended for distribution. A locally built personal Mac app
does not require paid Apple Developer membership or distribution notarization;
local signing and macOS privacy permissions are separate concerns. Existing
tools call for Full Disk Access to Safari's bookmark file; verify what this app
actually needs on this Mac.

## Read-only feasibility findings

The target-Mac check on 2026-11-02 confirmed:

- The current CLI process can read Safari's binary bookmark plist. This does
  not establish that the eventual app will have the necessary privacy permission.
- Every inspected ordinary bookmark has a `dateAdded` field encoded as a plist
  date. No timestamp values, bookmark titles, URLs, or UUID values were displayed.
- Folder and bookmark records have UUIDs, with no duplicate UUIDs observed.
- The active Command Line Tools installation provides an ARM64 Swift compiler.

The older community fixture did not expose ordinary-bookmark timestamps, but
the target Mac does. The meaning and preservation of `dateAdded` across imports
and iCloud have not been verified; the agreed merge does not depend on it.
These initial checks did not modify Safari or Linkwarden data. The subsequent
native write experiment is recorded below.

## Native feasibility prototype

The throwaway probe is captured on branch `prototype/safari-plist-feasibility`.
From that branch it runs without dependencies:

```sh
swift prototypes/safari-plist-probe.swift
```

By default it checks synthetic data and a temporary copy of the actual Safari
plist. It adds a test folder, nested folder, and bookmark; serializes and reads
them back; removes only the test subtree; and checks that every original plist
value and file permissions are preserved. It also checks rejection of an
already-stale write. Temporary copies are removed after the checks.

Both scratch checks passed on the target Mac. These are native serialization
and filesystem results, not evidence that Safari reloads the edited file or
that iCloud propagates the change.

`--live-status` is read-only. The separate `--live-create` and `--live-remove`
modes require approval before execution. They use local backups and a fresh
byte comparison before atomic replacement, but cannot eliminate a race with
an uncooperative concurrent writer. Removal only targets the known test UUIDs
and refuses unexpected contents; it never restores an old whole-library backup.

### Observed local result

The approved live experiment on 2026-11-02 established:

- Safari noticed the added test subtree while running, without a reload
  command, AppleScript, UI input, or focus change.
- A comparison with the pre-write backup found every pre-existing plist value
  unchanged after creation.
- A changed test title appeared in the local plist with the original test UUIDs.
  Safari also attached Sync metadata to all three test records.
- The user quit and reopened Safari and reported the test data still present.
  A subsequent native read confirmed the original UUIDs and changed title.
- Separately approved cleanup removed only the test subtree. Safari's visible
  Favorites updated, and every non-test plist value matched the fresh backup.
  The disposable data is no longer present on this Mac.

The user subsequently clarified that no other iCloud device was available.
Therefore neither outbound nor inbound cross-device propagation, including
cleanup propagation, is verified. A local title change and Sync metadata do
not establish an end-to-end iCloud round-trip.

**Update 2026-12-15:** with the full app syncing a real folder pair, the user
confirmed that bookmarks written by Marksman on the Mac appeared in Safari on
their iPhone, so outbound (Mac → iPhone) iCloud propagation is verified.
Inbound propagation (iPhone → Mac → Linkwarden) has not been specifically
checked yet.

Private pre-write backups remain under
`~/Library/Application Support/SafariLinkwardenSync-PROTOTYPE/backups/`.
No actual bookmark contents or backup files are stored in the repository.

**Verdict:** native, background plist modification is locally feasible on the
tested Mac. Cross-device iCloud behavior and true concurrent-writer behavior
remain unverified; only rejection of an already-stale snapshot was exercised.
Do not treat this experiment as a guarantee of safe unattended synchronization
or as authorization to enable live deletion propagation.

## Native app implementation

The implementation is a dependency-free Swift package. `SyncCore` owns the
baseline-aware planner, durable JSON histories, and Safari/Linkwarden adapters;
`SyncApp` owns the AppKit menu-bar lifecycle and SwiftUI Settings. The packaged
app is locally ad-hoc signed and starts disabled.

Each approved run verifies its preview and remembered baseline are still
current, acquires a cross-process lock, applies Linkwarden then Safari changes,
and saves history only after fresh reads confirm the outcome. A partial failure
leaves old history intact; a fresh preview can recognize partial creations
without copying them again.

Linkwarden pagination must complete and link counts must agree across all
returned collections, including locations outside the selected tree. This
prevents an out-of-scope move hidden by search indexing lag from becoming false
deletion evidence. Incomplete reads pause syncing rather than implying absence.

Safari writes preserve opaque plist fields, back up the current file privately,
and reject changed source bytes before atomic replacement. The production
reader also accepts empty Safari folders whose `Children` key is absent,
while rejecting malformed present values and ambiguous UUIDs.

The behavioral checks cover reconciliation, disposable plist mutations,
authenticated HTTP fixtures, durable restart, partial-run recovery, and guarded
deletions. The actual Safari library also passed a read-only parser check with
no bookmark contents displayed. The release bundle builds and verifies its
local signature. Native UI/privacy access, a real Linkwarden server, and
cross-device iCloud behavior still require local end-to-end validation; no real
credentials were entered or production library writes enabled by this build.

## References

- [Domain vocabulary](GLOSSARY.md)
- [safari-bookmarks-cli](https://github.com/evilmarty/safari-bookmarks-cli)
- [Inspected Safari fixture](https://github.com/evilmarty/safari-bookmarks-cli/blob/main/tests/support/fixtures/Bookmarks.xml)
- [floccus-safari-sync](https://github.com/jasonwaters/floccus-safari-sync)
- [Floccus baseline-based synchronization](https://github.com/floccusaddon/floccus/blob/develop/src/lib/strategies/Default.ts)
- [Floccus Linkwarden adapter](https://github.com/floccusaddon/floccus/blob/develop/src/lib/adapters/Linkwarden.ts)
- [Linkwarden collection model](https://github.com/linkwarden/linkwarden/blob/main/packages/prisma/schema.prisma)
- [Apple developer accounts](https://developer.apple.com/help/account/basics/about-your-developer-account/)
- [Apple notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
