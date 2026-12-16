# Safari-Linkwarden Bookmark Sync

A personal bookmark library shared between Safari and Linkwarden.

## Language

**Additive merge**:
Combining the bookmarks and folders present in either side of the sync scope without propagating deletions. An item removed from only one side remains part of the shared library.
_Avoid_: Full two-way sync, deletion-aware sync

**Sync baseline**:
The last confirmed state of paired bookmarks and folders on each side of the shared library. It distinguishes newly encountered items from previously shared items that have disappeared.
_Avoid_: Date added, current library

**Deletion-aware sync**:
Synchronizing additions and recognized deletions of previously shared bookmarks and folders. A missing item is not a recognized deletion without a trusted sync baseline.
_Avoid_: Additive merge

**Sync scope**:
The selected Safari folder and Linkwarden collection, including their descendants, whose bookmarks participate in synchronization. Bookmarks outside this scope are not part of the shared library.
_Avoid_: Entire library, all bookmarks

**Sync pair**:
The selected root Safari folder and root Linkwarden collection that establish the sync scope.
_Avoid_: Account pair

**Folder pair**:
A Safari folder and Linkwarden collection representing the same logical folder within the shared library. Their names and positions may differ without changing that association.
_Avoid_: Name match

**Bookmark match**:
An initial correspondence between bookmarks with exactly the same saved URL within a folder pair, regardless of their titles. Differences in URL scheme, query string, or fragment make bookmarks distinct, as do different folder pairs.
_Avoid_: Similar link, canonical URL

**Bookmark pair**:
A Safari bookmark and Linkwarden link representing the same shared bookmark after a bookmark match or an additive merge. Their association persists even when either bookmark is edited or moved within the sync scope.
_Avoid_: URL match
