<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Marksman app icon">
</p>

<h1 align="center">Marksman</h1>

<p align="center">
  <strong>Two-way Safari ↔ Linkwarden bookmark sync, right from your Mac's menu bar.</strong>
</p>

<p align="center">
  <a href="https://github.com/rawrspace/marksman/releases/latest"><img src="https://img.shields.io/github/v/release/rawrspace/marksman?label=release&color=5b4bdb" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1f7ae0?logo=apple&logoColor=white" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-native-555" alt="Apple silicon native">
  <a href="https://github.com/rawrspace/marksman/releases"><img src="https://img.shields.io/github/downloads/rawrspace/marksman/total?color=555" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-555" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/rawrspace/marksman/releases/latest/download/Marksman.zip"><b>⬇ Download Marksman</b></a>
  &nbsp;·&nbsp;
  <a href="#installation">Installation</a>
  &nbsp;·&nbsp;
  <a href="#faq">FAQ</a>
</p>

<p align="center">
  <img src="docs/images/settings.png" width="620" alt="Marksman settings window with sync turned on">
</p>

Marksman keeps a Safari bookmarks folder and a [Linkwarden](https://linkwarden.app)
collection in step. Save a link in Safari and it appears in Linkwarden; save one in
Linkwarden and it appears in Safari. Delete one, and Marksman removes it from the other
side too, once it's sure you meant it.

It starts switched off and never touches a bookmark until you've reviewed and approved
exactly what will change.

## Highlights

|   |   |
|---|---|
| 🔁 **Two-way sync** | Links and folders added on either side are created on the other, with their original titles. Subfolders and sub-collections are included. |
| 👀 **Preview first** | The first sync, and anything risky, is shown as a list of changes for you to approve. Nothing happens behind your back. |
| 🗑️ **Deletions that stick** | Marksman remembers which bookmark is which on each side, so a link you delete is removed on the other side instead of coming back. |
| 🛡️ **Careful by default** | Folder deletions and large batches always ask first. Conflicts, ambiguous folder names or incomplete server reads pause syncing instead of guessing. |
| ⏱️ **Hands-off** | Syncs hourly (or on your schedule), after your Mac wakes and when the network comes back. **Sync Now** is one click (⌘R) away. |
| 🔒 **Private** | Your access token lives only in your Keychain. Bookmarks go straight between your Mac and your Linkwarden server; nothing else is contacted, and no bookmarks or credentials are logged. |

### Review every change before it happens

<p align="center">
  <img src="docs/images/preview.png" width="620" alt="A preview listing four additions and one deletion">
</p>

Each change shows which side it applies to, where it will go and its URL. Approve it
and Marksman applies the changes and turns on automatic sync.

### Always one glance away

The menu bar icon shows Marksman's state, and its menu has the status, the time of the
last sync, **Sync Now**, **Pause Syncing** and **Settings…**.

<p align="center">
  <img src="docs/images/menu-bar-states.png" width="520" alt="Menu bar icon in each state, on light and dark menu bars">
</p>

| Icon | Meaning |
|---|---|
| Ring with outlined bookmark | Sync is on and up to date |
| Ring with filled bookmark | A preview is waiting for your review |
| Faded ring | Paused, or not set up yet |
| Circular arrows | Syncing now |
| Warning triangle | Something needs attention; details are in Settings |

## Installation

**Requirements:** macOS 13 Ventura or later on an Apple silicon Mac, Safari, and a
[Linkwarden](https://linkwarden.app) server (self-hosted or cloud) with an access token.

1. **Download** [`Marksman.zip`](https://github.com/rawrspace/marksman/releases/latest/download/Marksman.zip)
   from the latest release and unzip it.
2. **Move** `Marksman.app` into your **Applications** folder.
3. **Open** it. macOS will block the first launch because Marksman isn't notarized.
   Follow [First launch](#first-launch) below; you only need to do this once.

### First launch

Marksman is a free, independent app. It's signed, but not **notarized**, because that
requires a paid Apple Developer membership. So the first time you open it, macOS shows
*"Marksman" Not Opened* and refuses to open it. To allow it:

1. Click **Done** on the warning.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
   You'll see *"Marksman" was blocked to protect your Mac*.
3. Click **Open Anyway**, confirm with Touch ID or your password, then click
   **Open Anyway** once more.

That's it: macOS remembers your choice. (On macOS 15 and later, Control-clicking the app
and choosing **Open** no longer works around this; use the steps above.)

<details>
<summary><b>Prefer the terminal?</b></summary>

Remove the "downloaded from the internet" flag instead. Only do this for a download
you trust:

```sh
xattr -dr com.apple.quarantine /Applications/Marksman.app
```

To check your download, compare its checksum with the SHA-256 listed in the release
notes:

```sh
shasum -a 256 ~/Downloads/Marksman.zip
```

</details>

### Grant Full Disk Access

Safari keeps its bookmarks in a protected location, so Marksman needs Full Disk Access
to read and update them.

1. Open **System Settings → Privacy & Security → Full Disk Access**.
2. Click **+**, choose **Marksman** from Applications, and make sure it's switched on.
3. Quit Marksman from its menu and open it again.

## Getting started

Marksman opens its Settings window on first launch; after that, it lives in the menu bar.

1. **Connect.** Enter your Linkwarden server address and an access token (create one
   in Linkwarden's settings), then click **Connect & Refresh Folders**.
2. **Pair folders.** Choose the Safari folder and the Linkwarden collection to keep in
   sync. Everything inside them is included.
3. **Preview.** Click **Generate Preview**. The first sync only adds what's missing on
   each side; it never deletes anything.
4. **Approve.** Check the list, then click **Approve & Enable Sync**.

From then on Marksman syncs automatically. Turn on **Launch at login** if you'd like it
to start with your Mac (macOS may ask you to approve it under **System Settings →
General → Login Items**).

> [!TIP]
> Trying Marksman for the first time? Pair a new, empty test folder and collection
> first. Add a few links on each side, sync, then delete one and watch what happens.

## Updating

Download the new release, quit Marksman, replace the app in **Applications** and open
it again. Every release is signed with the same certificate, so Full Disk Access and
your settings carry over. See [Releases](https://github.com/rawrspace/marksman/releases)
for what's new.

## FAQ

<details>
<summary><b>Is it safe to point at my real bookmarks?</b></summary>

Marksman is built to be cautious: it previews changes before the first write, backs up
Safari's bookmarks file before every change (keeping the latest 20), only edits the
folder you picked, and pauses rather than guesses whenever something looks off.

That said, Safari's bookmarks file format is **undocumented**, and Marksman can't fully
rule out a clash if Safari or iCloud writes at exactly the same moment. Keep Safari
open while it syncs, and consider starting with a test folder.

</details>

<details>
<summary><b>Will my bookmarks sync to my other devices?</b></summary>

Yes. Marksman edits Safari's bookmarks on your Mac, and Safari's own iCloud sync carries
them to your iPhone and iPad as usual. Bookmarks Marksman adds on the Mac have been
confirmed to show up in Safari on iPhone. Bookmarks you add on an iPhone reach
Linkwarden the same way in reverse (iCloud brings them to the Mac, then Marksman syncs
them), as long as the Mac is on and Marksman is running.

</details>

<details>
<summary><b>What happens if I rename or move a folder?</b></summary>

Renames and moves stay on the side where you made them; Marksman doesn't copy them
across. A folder moved *outside* the paired folder pauses syncing so you can check it.

</details>

<details>
<summary><b>Why did syncing pause?</b></summary>

Marksman pauses instead of guessing. Common reasons: a bookmark was edited on one side
and deleted on the other; two sibling folders have the same name; a big batch of
deletions needs your approval; or your Linkwarden server hasn't finished indexing new
links yet. The details are shown at the top of Settings.

</details>

<details>
<summary><b>Where is my data stored?</b></summary>

Settings, sync history and Safari backups are in
`~/Library/Application Support/Marksman/`. Your access token is in your
login Keychain under **Marksman**. Marksman only talks to the Linkwarden server you
enter.

</details>

<details>
<summary><b>How do I uninstall it?</b></summary>

1. Turn off **Launch at login** in Settings, then quit Marksman from its menu.
2. Delete **Marksman** from Applications.
3. Optionally, delete `~/Library/Application Support/Marksman/` (settings,
   history and backups) and the **Marksman** item in Keychain Access, and remove
   Marksman from **Full Disk Access**.

</details>

<details>
<summary><b>How does syncing work under the hood?</b></summary>

- The first sync merges: it adds what's missing on each side and deletes nothing.
  Marksman then records which Safari bookmark matches which Linkwarden link, and each
  side's last confirmed state.
- Later, a bookmark that disappears from one side is deleted from the other, as long
  as it's unambiguous. If Linkwarden removes one of two identical links, Marksman
  keeps using the copy that's left.
- Links match by exact URL within corresponding folders; different schemes, queries
  and fragments count as different links. Titles and Linkwarden metadata are never
  overwritten.
- Folder deletions, and deletion batches over 20% of either side (or over 1,000
  items), always need approval. Missing or damaged history triggers a fresh,
  merge-only preview.
- Linkwarden reads must be complete (every page, matching counts) before anything is
  treated as deleted.
- Safari changes are written as one verified batch: back up, check the file hasn't
  changed since it was read, then replace it in one step, keeping fields Marksman
  doesn't know about. A failed run never updates the sync history.

See [DESIGN.md](DESIGN.md) for the full design.

</details>

## Building from source

You'll need Apple's Command Line Tools (`xcode-select --install`). No full Xcode, paid
developer account or external packages are required.

```sh
git clone https://github.com/rawrspace/marksman.git
cd marksman
make test   # run the checks
make app    # build dist.noindex/Marksman.app
```

Copy `dist.noindex/Marksman.app` to **Applications**, then
[grant Full Disk Access](#grant-full-disk-access). Apps you build yourself skip the
first-launch warning.

macOS ties Full Disk Access to the app's signature. If a code-signing certificate named
**Marksman Signing** is in your login keychain, `make app` uses it, so the permission
survives rebuilds; otherwise you'll need to re-add the app after each build. Set
`SIGN_IDENTITY` to use a different certificate.

<details>
<summary><b>Development notes</b></summary>

| Command | What it does |
|---|---|
| `make test` | Runs the planner, Safari-file, Linkwarden-API and saved-state checks against disposable files and fake HTTP responses. Never touches real bookmarks or servers. |
| `make app` | Builds and signs `dist.noindex/Marksman.app` (`.noindex` keeps Spotlight from listing it twice). |
| `make icon` | Redraws `Packaging/AppIcon.icns` from `scripts/make-icon.swift`. |
| `make screenshots` | Regenerates `docs/images/` from sample data; never reads your settings, Keychain or bookmarks. |
| `swift run SyncCoreChecks --safari-readonly` | Checks that your real Safari bookmarks file parses (read-only). |

- `Sources/SyncCore`: Safari and Linkwarden adapters, the sync planner and saved state.
- `Sources/SyncApp`: the menu bar app and Settings window.
- `prototypes/`: the original Safari-file feasibility probe.
- [DESIGN.md](DESIGN.md) and [GLOSSARY.md](GLOSSARY.md): design and vocabulary.

**Releases** are automatic. When a push to `main` on GitLab changes the app
(`Sources/`, `Packaging/`, `scripts/`, `Package.swift` or `Makefile`), GitLab CI
(`.gitlab-ci.yml`) tags it with the next patch version. The push mirror carries the tag
to GitHub, where `.github/workflows/release.yml` runs the checks, builds and signs the
app with that version, and publishes `Marksman.zip`. Docs-only pushes don't release.
To jump to a new minor or major version, set `CFBundleShortVersionString` in
`Packaging/Info.plist` (for example `0.2.0`); the next release uses it, and patch
numbers continue from there.

Changes to files under `.github/workflows/` must also be pushed to GitHub directly:
GitHub refuses them from the mirror's deploy key.

</details>

## License

Marksman is released under the [MIT License](LICENSE).

---

<p align="center">
  <sub>Marksman is an independent project, not affiliated with Apple or Linkwarden.</sub>
</p>
