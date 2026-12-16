<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Marksman icon">
</p>

<h1 align="center">Marksman</h1>

<p align="center">
  Two-way Safari ↔ Linkwarden bookmark sync, in your Mac's menu bar.
</p>

Marksman keeps one Safari bookmarks folder and one [Linkwarden](https://linkwarden.app)
collection in step: links and folders you add on either side show up on the other,
and deletions you make are carried over once Marksman is sure they were intentional.
It starts switched off and never writes a bookmark until you've reviewed and approved
a preview of exactly what will change.

<p align="center">
  <img src="docs/images/settings.png" width="560" alt="Marksman settings window, sync on">
</p>

## Features

- **Two-way sync** between a Safari folder (with its subfolders) and a Linkwarden
  collection (with its sub-collections). Missing links and folders are created on
  both sides, using the source's title.
- **Preview before anything is written.** The first sync, and any risky change, is
  shown as a list of additions and deletions for you to approve.
- **Safe deletions.** Marksman remembers which bookmark is which on each side, so a
  link you delete is removed on the other side instead of being re-added. Folder
  deletions and large batches always ask first.
- **Duplicate-aware.** If Linkwarden removes one of two identical links, Marksman
  quietly keeps using the copy that's left instead of stopping.
- **Runs on its own.** Syncs on a schedule (hourly by default), after waking from
  sleep and when the network comes back, or right away with **Sync Now** (⌘R).
- **Conservative by design.** Conflicting edits, moves out of the selected folder,
  ambiguous folder names or incomplete server reads pause syncing rather than guess.
  Titles, Linkwarden metadata, folder renames and existing duplicates are left alone.
- **Private.** The access token lives only in your Keychain, and no bookmark contents
  or credentials are logged.

### Review changes before they happen

<p align="center">
  <img src="docs/images/preview.png" width="560" alt="Pending changes awaiting approval">
</p>

Every change shows which side it applies to, where it goes and the URL. Approving
applies the changes and turns automatic sync on.

### Menu bar

The menu bar icon is a small version of the app icon and shows the current state at
a glance. Its menu has the status, the last sync time, **Sync Now**, **Pause/Resume**
and **Settings…** (⌘,).

<p align="center">
  <img src="docs/images/menu-bar-states.png" width="520" alt="Menu bar icon states">
</p>

| Icon | Meaning |
|---|---|
| Ring with outlined bookmark | Sync is on and up to date |
| Ring with filled bookmark | A preview is waiting for your review |
| Faded ring | Paused, or not set up yet |
| Circular arrows | Syncing now |
| Warning triangle | Something needs attention; details are in Settings |

## Install

Requires macOS 13 or later.

1. Download the latest `Marksman-<version>.zip` from
   [Releases](https://github.com/rawrspace/marksman/releases), unzip it and move
   **Marksman.app** to your **Applications** folder.
2. Open Marksman. The first launch is blocked; see
   [Opening an app that isn't notarized](#opening-an-app-that-isnt-notarized) below.
3. In **System Settings → Privacy & Security → Full Disk Access**, add Marksman, then
   quit and reopen it. (Safari's bookmarks file is protected.)
4. Marksman opens Settings on first launch; afterwards it lives in the menu bar.
   Enter your Linkwarden server and an access token, then choose
   **Connect & Refresh Folders**.
5. Pick the Safari folder and Linkwarden collection to pair. Keep Safari open while
   Marksman writes.
6. Choose **Generate Preview**, review the list, then **Approve & Enable Sync**.

**Launch at login** is optional and may need approval under **System Settings →
General → Login Items**.

To update, quit Marksman, replace the app in Applications and reopen it. Releases are
all signed with the same certificate, so Full Disk Access carries over.

### Opening an app that isn't notarized

Marksman is free and built without a paid Apple Developer account, so it's signed
with its own certificate but not **notarized** by Apple. The first time you open it,
macOS says it can't verify that Marksman is free of malware and won't open it.
To allow it once:

1. Open Marksman and click **Done** on the warning.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
   You'll see *"Marksman" was blocked to protect your Mac*.
3. Click **Open Anyway**, confirm with your password or Touch ID, then click
   **Open Anyway** again in the next dialog.

macOS remembers this, so later launches open normally. On macOS 15 and later,
Control-clicking the app and choosing **Open** no longer skips this check; use the
steps above.

If you prefer the terminal, you can remove the "downloaded from the internet" flag
instead. Only do this for a download you trust:

```sh
xattr -dr com.apple.quarantine /Applications/Marksman.app
```

You can check the download against the SHA-256 checksum listed on its release page:

```sh
shasum -a 256 ~/Downloads/Marksman-*.zip
```

### Build from source

Needs Apple's Command Line Tools (`xcode-select --install`); no paid developer
account, external packages or full Xcode.

```sh
make test   # run the checks
make app    # build dist.noindex/Marksman.app
```

Copy `dist.noindex/Marksman.app` to `/Applications`, then follow the steps above from
step 3. A locally built app doesn't need the **Open Anyway** step.

macOS ties Full Disk Access to the app's code signature. `make app` signs with a
certificate named **"Marksman Signing"** if it's in your login keychain, so the
permission survives rebuilds. Without it the build falls back to ad-hoc signing, and
you'll need to re-add Marksman under Full Disk Access after each rebuild. Set
`SIGN_IDENTITY` to use a different certificate. After rebuilding, quit and reopen
Marksman to run the new version.

## How syncing works

The first sync only merges: it adds what's missing on each side and deletes nothing.
Marksman then records which Safari bookmark (by UUID) matches which Linkwarden link
(by ID), along with each side's last confirmed state. On later runs a bookmark that
disappears from one side can be deleted from the other, instead of being re-created.

- Links match by exact URL within corresponding folders. Different schemes, queries
  and fragments count as different links.
- Folder deletions, and deletion batches over 20% of either tree (or over 1,000
  items), need a fresh approval for that run.
- Missing or damaged sync history triggers a fresh merge-only preview.
- Linkwarden reads must be complete (all pages, matching counts) before anything is
  treated as deleted. If the server's search index is behind, sync pauses until it
  catches up.
- Safari changes are written as one verified batch: Marksman backs up the bookmarks
  file, checks it hasn't changed since it was read, then replaces it atomically.
  Only the selected folder is edited and unknown fields are preserved. The latest 20
  backups are kept.
- A failed or partial run doesn't update the sync history. Retry with a fresh
  preview rather than restoring an old backup over newer changes.

> [!WARNING]
> Safari's bookmarks file format is **undocumented**. These checks reduce the risk
> but can't fully rule out a clash with Safari or iCloud writing at the same moment.
> Sync across devices via iCloud hasn't been verified. Marksman is a personal,
> experimental tool, not an Apple-supported integration.

Settings, sync history and backups are stored in
`~/Library/Application Support/SafariLinkwardenSync/`; the token is in Keychain under
**Marksman**.

## Development

| Command | What it does |
|---|---|
| `make test` | Runs the planner, Safari-file, Linkwarden-API and saved-state checks. They use disposable files and fake HTTP responses, so they never touch real bookmarks or a real server. |
| `make app` | Builds and signs `dist.noindex/Marksman.app`. (`.noindex` keeps Spotlight from listing it next to the installed app.) |
| `make icon` | Redraws `Packaging/AppIcon.icns` from `scripts/make-icon.swift`. |
| `make screenshots` | Regenerates the images in `docs/images/` from sample data. It never reads your real settings, Keychain or bookmarks. |
| `swift run SyncCoreChecks --safari-readonly` | Checks that your real Safari bookmarks file parses, read-only; prints only a folder count. |

### Releases

The canonical repository is on a private GitLab, which mirrors every push to
[GitHub](https://github.com/rawrspace/marksman). On each push to `main`, a GitHub
Actions workflow (`.github/workflows/release.yml`) checks the version in
`Packaging/Info.plist` (`CFBundleShortVersionString`). If that version hasn't been
released yet, it runs the checks, builds and signs the app with the
"Marksman Signing" certificate (stored as repository secrets), and publishes
`Marksman-<version>.zip` as a GitHub release. To ship a new release, bump the version
and push.

The checks use only Swift and Foundation because Command Line Tools don't include
XCTest. Before pointing Marksman at your real library, try it on a disposable folder
pair: preview the merge, add links on both sides, restart the app, then delete a
test bookmark and review the result.

The code is split into `Sources/SyncCore` (Safari and Linkwarden adapters, the sync
planner and saved state) and `Sources/SyncApp` (the menu bar app and Settings
window). `prototypes/` holds the original Safari-file feasibility probe. See
[DESIGN.md](DESIGN.md) and [GLOSSARY.md](GLOSSARY.md) for the design and vocabulary.
