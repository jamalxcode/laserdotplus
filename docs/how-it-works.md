# How Laserdot+ works now

- **Engine:** `laserdotd` (Go), started by the app and bundled in it; it denies itself the network before anything
  else and is the only writer of each index. This Mac's index: `~/Library/Application Support/laserdotplus/index.db`
  (the home folder is indexed on first use). A drive's index: `/Volumes/<drive>/.laserdot/` (read-only drives: on
  this Mac until the drive leaves). This Mac's index uses SQLite's WAL; a drive's index uses the plain rollback
  journal (`journal_mode=DELETE`, `synchronous=FULL`): no memory-mapped `-shm` file on a drive (a slow SD card wedged
  under it on Windows, 2026-12-25) and nothing left behind when a drive is pulled out; an older drive index in WAL
  mode is switched when opened.
- **Windows engine (branch `windows`, not released):** `GOOS=windows` builds and the whole engine suite passes on
  GitHub's Windows machines (CI job `windows`, not blocking yet). Windows files: `scan/drives_windows.go` (drive
  letters, label, serial, GUID; `ListVolumes("")`), `scan/statfs_windows.go`, `scan/stat_windows.go` (creation
  time, OneDrive placeholders; no file IDs), `scan/trash_windows.go` (SHFileOperationW, Recycle Bin),
  `index/mmap_windows.go` (the snapshot is read, not mapped: Windows cannot replace a mapped file),
  `daemon/takeover_windows.go` (LockFileEx), `daemon/background_windows.go` (background priority),
  `sandbox/sandbox_windows.go` + `probe_windows.go` (firewall rules; a TCP connection to 192.0.2.1 must be refused),
  `media/open_windows.go` (`OpenRead`: full sharing). Drive indexes store "/" (`Db.stored` uses `filepath.ToSlash`;
  `likeUnder`); names with `\` or `:` are refused on Windows. `crash.Redact` hides Windows paths.
- **Windows window (branch `windows`, not released):** `windows/` — `LaserdotKit` (C#, any OS: the engine client
  over the Unix socket with `AddressFamily.Unix`, starting `laserdotd.exe` from the app's folder, the query built as
  the Mac app builds it, sizes and dates, path redaction), `LaserdotKit.Tests` (against a real laserdotd; runs on
  Linux too), `LaserdotPlus` (WinUI 3 written in code, no XAML files; unpackaged and self-contained). The engine's
  messages are kept in memory only, paths hidden. Every engine call and file read runs off the UI thread; a late
  search answer is dropped. CI (`windows` job): no network code in `windows/`, the client tests, `dotnet publish`,
  then the self-test (`SelfTest.cs`: index a folder, search, suggestions, nothing found, a kind, the grid, a video's
  details and frames, a photo's Map, what several files share, a folder, Select All; seven screenshots printed as
  `=== SCREENSHOT name.png`, judged by `windows/check-selftest.py`; it must not write to `%LOCALAPPDATA%`).
  `windows/typecheck.sh` compiles the app on Linux (no packaging) before a run on the PC. The window is split in
  partial files: `MainWindow.cs` (layout, engine, search), `.Choices` (drop-downs, kinds, pills), `.Sidebar`
  (places, drives' menu), `.Help` (suggestions, nothing found), `.Actions` (open, Recycle Bin and Ctrl+Z, Select
  All), `.Details`, `.More` (map, frames, folder, related, similar, rename, in common); `FileViews` (virtualized list
  and grid), `Pictures` (in-memory decoding, three at a time, videos one at a time, 120 MB cache), `RecycleBin`
  (restore through the shell's Recycle Bin folder), `Settings` (view, sort, tile size only). `CleanUpWindow` (+`.Pages`): the
  seven Clean Up tabs on the kit's `FindDuplicates`/`DupeProgress`/`CleanupPreview`, `Junk`/`JunkFound`, `Search`,
  `Broken`, `OddOnesOut`, `Details` + `NameSense`, `Compare`; moves go through `MainWindow.MoveToRecycleBin` (500 at a
  time, Ctrl+Z restores). The self-test makes a copy, junk and a broken video in its test folder, finds them, moves
  the copy to the Recycle Bin and puts it back. Updates: `MainWindow.Updates.cs` (Tools menu, the rhythm in settings.json, a check at start and
  every hour when due) runs `windows/UpdateCheck` (`laserdotplus-update-check.exe`, one self-contained file beside the
  app, the only Windows code with network access; CI's grep skips that folder only). CI checks it on the owner's PC
  against GitHub: the latest version, its installer downloaded and checked with `--check-only`, a missing version
  refused; nothing is installed. The window's icon is the Mac app's (`windows/make-icon.py` turns `app/Resources/AppIcon.png` into
  `AppIcon.ico`: the .exe, each window's title bar, the Start menu entry and Settings ▸ Apps). The installer is `windows/installer/LaserdotPlus.wxs` (WiX 5, run as a .NET tool in
  the job's temp folder): the published app folder, a Start menu entry, and `netsh` block rules named
  `LaserdotPlus-engine-no-network` as `internal/sandbox.FirewallRules` adds them. `-d Test` builds the test copy CI
  installs and removes (`laserdotd --check-network` prints "network blocked" and exits, or fails). `release.yml`'s
  `windows` job adds the MSI from this commit's passing windows job to the release, after either way of releasing. Drive letters are asked about all at once, each for at
  most 2 s (`scan.volumeAtWithin`): a card reader that hangs (seen on the owner's PC: `os.Stat("D:\\")` never
  returned, and no drive showed) is left out, or keeps its last answer, instead of holding up every drive. A letter that is there but stuck is listed with the state
  `not_answering` ("Not answering · take it out and put it back in"). Polled roots (every Windows root, until
  `ReadDirectoryChangesW` is added; network shares on the Mac) rest ten times as long as their last walk took, at
  least the 60 s interval, so a big slow card is never walked back to back.
  `LASERDOT_DRIVE_DIAG=1 go test ./internal/scan ./internal/core -run 'Windows.*Diagnostic' -v` says what Windows
  reports for each letter (type, file system, how long each question takes; no labels or files).
  The `windows` job runs on the owner's Windows PC (runner `winpc`, label `laserdot-windows`) when the repository
  variable `WIN_RUNNER` has any value; otherwise on GitHub's `windows-latest`. On that PC the self-test must never
  see the owner's files: it refuses to start without its own index (`LASERDOT_DB`) and an empty drives folder
  (`LASERDOT_VOLUMES` → `laserdotd --volumes`); the report names only files in its test folder, counts any other
  (`outside`, which fails it), and the screenshots are printed only when `outside` is 0. The client tests use an
  empty drives folder too. The window's words for the engine's keys (`details.*`, `refine.*`) come from the Mac
  app's `en.lproj` through `windows/gen-strings.py` → `Strings.generated.cs` (CI fails when it is stale). The
  window is sized in points (scaled by the display), and on a narrow window the details panel hides first.
- **Privacy in the engine:** duplicate fingerprints are kept only for this Mac's files (a drive's are computed per
  scan, in memory); files opened on a drive are not recorded; the crash log and the engine's messages have paths
  replaced by `<path>`; the app keeps the engine's messages in memory only.
- **Drives:** the app asks for the list every 3 s on its own connection; a writable drive with no index starts
  indexing by itself (not an installer disk image); read-only, locked and detached drives show what they need.
- **Following changes:** the engine counts every change it applies (`core.Changes`: files added, removed, moved
  or changed by the watcher — FSEvents on this Mac and on drives — and drives attached or gone) and reports it in
  `status.changes`; the app reads the status every 3 s and searches again when the count moved, keeping the
  selection where it still exists. A file deleted or moved out of the place in Finder leaves the list.
- **Search:** the toolbar's words, plus the place (`volume:local` or `volume:"<drive>"`), plus each filter group's
  ticks joined with OR; with nothing typed, every file (`-kind:folder`). Results come 500 at a time; the engine sorts.
- **Search help (0.1.36):** plain words also match the media facets `index.TagFields` (title, artist, album, author,
  camera, lens, genre, description; `NameMatcher.Tags`), ranked after name matches; each hit carries `match` (the
  name's matched letters as Unicode-scalar ranges, from `NameMatcher.Ranges` and `fold.Offsets`) and `why` (the
  field and value when the name did not match). Size and length words (`query.amountPhrase`: "over 1 gb",
  "longer than 2 hours") and "vertical"/"horizontal" become filters. The app shows matches in bold (`nameText`) and
  the why line (`whyText`). Ops: `suggest` (the word at the cursor → filter names, values with counts, details
  holding it; `SuggestionRow` under the search box; `LibraryModel.completion` draws the rest of the word in grey after
  the text, and `searchKey`, in the window's key monitor while the box has focus, takes Tab (the picked or first
  suggestion), → (the grey completion, caret at the end only), ↓/↑, Return and Esc — a text field eats Tab and →
  before SwiftUI's key handlers), `relax` (a search that found nothing: each part
  left out in turn, with counts; buttons in the empty files area, `LibraryModel.take` removes the place, a choice, a
  left-out value or the words), `similar` (Find Similar in the right-click menu: `core.Similar` builds a search),
  `compare` (Tools ▸ Compare Places…: `core.Compare` matches two places' files by folded name + size, within the
  search box's words; `ComparePlacesView`). Nothing is stored: all of it is answered from the indexes in memory.
- **Filters:** the engine's `refine` answer for the current search, shown as Laserdot's compact choice bands above
  the files (`ChoiceBands`: one band per family, Okabe–Ito colour and icon; chips with counts in a `FlowLayout`; the
  calm view `RefineLogic.compact`, More choices for the rest). Click narrows (several in a group: OR), ⌥-click leaves
  out (a `-` word); chosen and left-out values are pills in the search box (`FilterPills`), after the chosen place (a drive or
  This Mac, its own pill with a drive icon; ✕ or Clear goes back to Everywhere).
- **Select All** (status bar, ⌥⌘A): loads the rest of the results (up to 200,000) and selects them — with a drive
  chosen, the whole drive. One file selected: its full path in the status bar.
- **Details:** the engine's `details` call reads the file's header on request and returns sections of key/value
  rows; nothing is stored. Videos get a 12-frame storyboard (macOS's reader, else the bundled ffmpeg).
- **Pictures:** icons from the file's type (no disk read); thumbnails through ImageIO / PDFKit / video frames, three
  at a time, newest first, only for rows on screen 0.2 s; kept in memory.
- **Window** (centred on the files): `VSplitView` of the top area (`TopArea`: the search box, view, size, sort and
  Review on one line, then — scrolling — the places band `PlacesBar` and the choice bands) and an `HSplitView` of the
  files (`FilesArea`) and the slim right pane (`DetailsView`: preview at the pane's width, two-column storyboard,
  small details); under them the clean-up tray when it holds something and the bottom bar (`BottomBar`: the selected
  file's icon, name, kind, size, date, badges and full path; several: count and size; none: count, Select All). Both
  dividers can be dragged. Plain split views, not `NavigationSplitView` (its sidebar does not show in window
  captures). Review mode covers the files area and a toolbar with the place's name, the view picker, Review, the size
  slider, sort and a search box.
- **Views:** list (`Table`, the engine sorts), thumbnails (`LazyVGrid`; videos scrub), contact sheet (eight frames per
  video, `FrameStrip`), groups (`GroupsView`: the engine's `groups` call puts the whole search, not just the loaded
  page, under headings — month, year, folder, kind, resolution, artist, album, camera, genre or file type — with
  count and size and the first 24 files of each; a heading folds; Show All adds the group's word to the search and
  switches to the list; selection and arrows follow the open groups' files, `LibraryModel.shownHits`). ⌘1–⌘4. A
  saved "timeline" view opens as groups.
- **Detail links** (0.1.37): the engine's `details` rows carry a `filter` (`codec:h264`, `res:4k`,
  `duration:118..122`, `width:… height:…`, `camera:"…"`, `taken:2024-03-02`, `lat:… lon:…`, `created:…`,
  `column:"…"`…); the side panel draws those values as links (`DetailLink`): a click searches for that alone, ⌘-click
  adds it to the search. The Where row links to `in:"<folder>"`. A test checks every link finds its own file.
- **Folder summary** (`folder_summary`): a folder selected, the side panel shows its files and folders, size, kinds,
  date range, main cameras/artists/albums/authors/genres (two files or more, four at most) and five biggest files —
  counted from the index in memory (`Store.Within`), nothing read from disk or written.
- **Related files** (`related`, `RelatedStrip`): up to 8, at most 3 per reason, in this order: pictures in the same
  folder that look alike (picture fingerprints, 1.5 s at most), the same camera within 3 hours, the same place
  (±0.003° lat, ±0.004° lon), the same album, the same artist, videos of a minute or more within 2% of its length,
  then the files beside it by name. Clicking one shows its folder with it selected.
- **Looks Like This** (`looks_like`, right-click a picture; `LooksBanner`): the place's pictures within a picture
  fingerprint distance of 16 (Find Duplicates uses 7), closest first, at most 500. Each call fingerprints the
  pictures not yet known for 8 s, then answers with how many of how many were compared; Keep Looking calls again.
  Fingerprints are kept exactly as Find Duplicates keeps them (`fpStore`): this Mac's in this Mac's index, a drive's
  in its signed file on the drive. The results replace the search's until ✕ (any new typing or place also ends it).
- **Range sliders** (0.1.38, `RangesBar`, toolbar Ranges / ⌘5, not remembered): the engine's `histogram` call spreads
  the search's files over `fsize`, `duration`, `modified` or `height`, each without its own range (so it can be
  dragged again). Bars have round edges (1-2-5 sizes; 5 s…24 h lengths; days for two months, months for three years,
  years — five-year steps beyond forty; 240p…8K heights); files bunched into fewer than four bars get eight even ones
  instead (exact bytes for sizes). Bars are drawn by √count so a few files show beside thousands. Dragging across bars
  `i…j` sets the choice `field:bins[i].lo..bins[j].hi` in group `range.<field>` — a pill — and every bar clears it.
- **What These Have in Common** (`common`, `CommonView`): what every selected file shares, the most telling first —
  kind, type, folder, video resolution, camera, lens, artist, album, genre, author, video and audio codec, software,
  the day/month/year taken (else changed), lengths within 10 % (searched ±2 %), sizes within twice (searched −20 %/+25 %),
  positions within about a kilometre. Each is a tick; the count of files the ticked words find in the place comes
  live; Show Files puts them in the search box.
- **Find Similar ▸ by…** (`similar` with `by`): look (Looks Like This), shoot (`camera:"…" taken:<day>`), place
  (±0.003° lat, ±0.004° lon), length (±2 %, at least 1 s), size (`kind:` and ±10 %), name (`nameFamily`: the name's
  words without the extension, numbers other than years, `v2`-style versions and words such as copy, final, edit),
  type (the 0.1.36 guess). The menu offers the ways that fit the file's kind; one that doesn't apply (a text file's
  place) gives a note saying why.
- **0.1.39 (the review's fixes):** Clean Up's tabs are `CleanupTab` duplicates, space, worth; Worth a Look
  (`WorthBar` + the old views) chooses a `WorthReason` (junk, bigOld, broken, unwanted, odd), each chip showing what its
  model found; `lookForAll()` (`LibraryModel+Cleanup.swift`) runs all five for the place and records it in
  `worthLookedAt`. The sidebar has places and saved views only (Clean Up open: no row chosen); the toolbar has view,
  size, sort, Ranges (titled), Clean Up, Review and the inspector; Tools in the menu bar has What Is This?, Review,
  Duplicates ⇧⌘D, Space ⇧⌘S, Worth a Look ⇧⌘J (and a submenu per reason), Compare. Choice bands start folded to one
  line (`FlowLayout(maxLines: 1)` puts the rest outside the window); the band's icon unfolds it. `TopArea` hides the
  choices and ranges while `reviewIndex` is set. The list's columns are customizable (`TableColumnCustomization`,
  not remembered); Created and Last Opened start hidden and show when sorted by. Nothing selected: `PlaceSummary` =
  the place line + `FreeSpaceList` (duplicates and each reason, counts only for the place last looked through) + the
  drive's Trash. `NameSense.suggest` needs the date taken, a title, the camera, or artist/album; resolution and length
  are only added to those, and the modified date is never used. `DetailLink` is in the link colour. Related on a
  drive file passes `savedOnly` to `lookAlike`: no picture is read; the target's own saved fingerprint and the saved
  ones in its folder decide (none saved: no look-alikes). `LibraryModel` is split: `+Actions` (open, rename, Trash,
  move, tray, review), `+Browse`, `+Cleanup`, `+Explore`, `+Sweep`. The self-test's 40,000-file step times the range
  bars, groups and related files with one file chosen, each a named `FreezeWatch.mark` step.
- **0.1.40 (the second review):** the window's subtitle is the place (and "indexing"), the count is the bottom bar's;
  the bottom bar's one-file line shows only while the side panel is hidden (or Review covers it); `PlaceSummary`
  starts with the place's name. `DetailsView.mergedDates` says equal dates once ("also modified, added to folder");
  "not recorded" rows stay. List: Size is 76 pt fixed; Where is the parent folder's name with `friendlyPath` on hover;
  Details min 90. "Everywhere" names the all-places place. Engine: a track count (`a.count`, `v.count`, `s.count`) is
  known only for a file with tracks, so `a.count:0` (Sound ▸ No sound) is videos and songs without sound. Choice
  bands pass the groups with a chosen value (`chosen`): their title reads "Kind, or"; the fold control is 28×20. The
  toolbar's Clean Up (`sparkles`) and Review show their titles. Tiles start at 120 pt. `RangesBar` charts a measure
  only when it has two or more bars (or a range chosen); the rest are one caption line (`flatText`). The self-test
  takes its first screenshots a second after the results arrive, types only after the dark-mode shot, and records each
  shot's table rows (`rows_<name>`) beside the files found (`results_<name>`); the checker compares them.
- **0.1.41 (the third review):** dates are `dateText`: "dd/MM/yy HH:mm", "Today HH:mm" (en_GB_POSIX); the engine's
  detail dates are written the same way (`dateLayout` in `details.go`, search words keep 2026-12-14) and the app turns
  today's into "Today" (`engineDateText`); What These Have in Common says a day "14/12/26", a month "Dec 2026".
  `NameSense` turns a taken date back into "2023-08-14" for a name. `follow` makes each `in:"…"` a pill (group
  `follow:<token>`, "In <folder>") and keeps the rest as text. Folder summary: "7 files · 229 KB" with no folders,
  "Changed …". `Storage("")` adds each attached drive as one row (`drive: true`, its whole index); This Mac hides
  them; root folders show by `friendlyPath`. The bottom bar's Trash for several files shows only with the side panel
  hidden; folders alone have no size. Tray: `traySummary` (no zero parts), `trayApplyTitle`. Clean Up and Review are
  toolbar toggles. What Is This?: Rename All and the R key hint only with a suggestion, else "No name to suggest".
  Common: field names primary, values secondary. `FreeSpaceList`: a look from any Clean Up list sets
  `worthLookedAt`; before any look one line; Look runs `lookForAll` (index only), no duplicates scan. Contact sheet:
  pictures and videos only, plus "N items … are in the list" and Show the List. `ModeHeader.done` is optional: Clean
  Up has one Done beside its tabs. Empty: "No files match" when something is typed or chosen; "Reading your drives…
  N files so far" while indexing with nothing typed.
- **0.1.42 (a place on the map):** the side panel's `photo.location` row moves to the top facts, under Where (`locationRow`; `isMapped` keeps it out of the Photo section, and a section left empty is not shown): the place to three
  decimals (`shortPlace`, a link to the files taken nearby) and "Map ↗", which opens
  `https://www.google.com/maps?q=<lat>,<lon>` (`mapURL`) with the app that opens web pages (`urlForApplication(toOpen:
  .html)`), so a Maps app is passed over. The app makes no request itself. The self-test gives `beach trip.jpg` a
  place (`app/scripts/add-gps.py`, an Exif GPS block) and checks the short place and the address.
- **0.1.43 (a code review's fixes):** cleanup (`cleanup.go`): `CleanupItem.Inode` (from `DupeMember.inode`) — a file
  replaced since the scan is skipped; `CleanupGroup.Exact` + `CleanupRequest.Check`: the preview compares each exact
  copy with the first kept copy by `QuickHash`, the check after the answer byte for byte (`sameContent`), so a stale
  remembered fingerprint can't pass; then `trashInBackground(expect:)` lstat-checks size, date and inode right before
  each `trashItem`. `DupesModel.take` is used at the end of a scan too (choices and the protected folder survive);
  `moveToTrash` never lets a protected file go. Similar groups: `joinClose` joins two groups only when every pair across
  is within the distance (closest pairs first, at most 250,000 checks), for pictures and videos; video pairs are walked
  (`eachPair`), not listed. Exact hashing stops on Stop (`FullHashStop`); ffmpeg runs under a context ended at the
  video time limit or Stop (a stopped video is not marked unreadable). Drives: an off-drive index is keyed by the
  volume UUID (`getattrlist` `ATTR_VOL_UUID`, `voluuid_darwin.go`) when there is one; `drive.dev`/`uuid` make
  `SyncDrives` detach a drive whose mount now holds another volume; `openDriveDB` refuses an encrypted index whose
  header is damaged; `PurgeOffDriveIndexes` deletes `work-*.db*` not held by an attached drive. Checksums: `ChecksumStatus.damaged`,
  a save renames a damaged list to `checksums.bin.damaged`, one job at a time (`ErrChecksumsBusy`). Watcher: after a
  failed apply the event ID is not saved until a full refresh succeeds; `ApplyChanges` applies every drive and joins
  the errors. Daemon: the per-connection watcher ends with the connection. `measurePackage`: an unreadable part makes
  the size partial (not cached). App: Undo (`restore`) runs off the main thread and names what could not go back;
  the tray keeps what did not move; one file's Trash and the "gone lately" look run off the main thread; auto-indexing
  retries after 5 minutes; `SavedViews.load` writes nothing until the new place's views are read; the history says
  "moved to the Trash". Updater: `finish()` removes the temporary folder on every exit; an old copy the Trash refused
  is set aside next to the app and put back if the new one can't go in. Tests: `internal/core/review4_test.go`.
- **Odd Ones Out** (`odd`, Clean Up tab `OddView`): per folder of at least 6 files — a picture, video, song, archive or
  app among a folder where 85% are another kind; a video whose resolution differs from the one 80% of 5 or more
  videos share; a file over 100 KB twenty times bigger or smaller than the folder's middle size. Sorted by folder.
- **Review mode** (⌘R, `ReviewView`): the results one at a time from the selection; ← → move, Space Quick Look,
  K keep (out of the tray), T trash, M move (into the tray), Esc closes.
- **Clean-up tray** (`LibraryModel.tray`): files marked from review mode or the right-click menu, by action; the bar
  under the files says "2 files for the Trash, 1 to move · 30 MB"; its button (Move to Trash…, Move…, Do Both…) confirms once, asks a folder for moves, then trashes and moves
  in one Undo group (moves take a new name when one is taken).
- **Actions:** Open, Show in Finder, Copy Path, Quick Look (Space, ⌘Y), Move to Trash (⌫, ⌘⌫) with Undo (⌘Z); a
  right-click on one of several selected files acts on all of them.
- **Releases:** each release carries `LaserdotPlus-<version>.dmg` and the same image as `LaserdotPlus.dmg`, so the
  README's link `releases/latest/download/LaserdotPlus.dmg` always downloads the newest version.
- **Quitting:** `applicationShouldTerminate` hides the window, asks the engine to stop on a background thread
  (`Engine.shutdown(waitForExit: false)`: the stop request, 2 s at most; no wait for the engine to exit — it saves
  on its own; one that does not answer gets SIGTERM) and then quits. Nothing waits on the main thread.
- **Updates:** Laserdot+ ▸ Check for Updates… (and once a day — at launch or while it stays open, on by default) runs the bundled
  `laserdotplus-update-check`, the only networked code: a HEAD request to github.com's latest-release address, whose
  redirect names the version. A newer version offers **Install and Relaunch**: the helper (`--install v --app path
  --pid n`) downloads `LaserdotPlus-v.dmg` from the release (redirects followed to `*.githubusercontent.com` only),
  checks the app in it has the same bundle id and that version, copies it next to the running app and prints `ready`;
  the app quits, the helper puts the old copy in the Trash, moves the new one in and opens it. Ephemeral session, no
  cookies or cache; nothing about the user or their files is sent. CI checks that no other code uses the network, that
  the helper names no host but github.com, and runs a real download-and-swap against the latest release.
- **Self-test** (CI): indexes fixtures and a mounted test drive, then search, a filter, each view, details, a detail
  link, a folder's summary, related files, Looks Like This, Odd Ones Out, a range slider, What These Have in
  Common, Find Similar by name (and by a place a text file can't have), Trash and Undo, review mode and the tray,
  with screenshots; it also checks the drive's index is on the drive and that nothing
  in this Mac's data folder names the drive's file.

- **Drag to select** (`Marquee.swift`): in the grid, contact sheet and groups a box drawn over the tiles selects
  what it touches, live (⌘/⇧ add); a drag that starts on a selected file drags it out instead.

- **A drive not ready yet** (`DrivesModel.isWaiting`: its index opening, first indexing, or busy) shows an hourglass
  in the places band and in its search-box pill, with what it waits for; the files area says so until its files arrive.
- **Opening a drive's index** (`AttachDrive`) does not take the engine's writer lock (this Mac's first home-folder index
  holds it for minutes): the mount is reserved in `attaching`, listed as `opening`, and a second request returns at
  once. The app sends it on a connection of its own (`Engine.driveAttach`) and asks for status one request at a time,
  so a slow engine never piles up threads or freezes the window.
- **Quitting** hides the window, stops the engine in the background and answers AppKit's "should terminate" through the
  run loop (`performSelector(onMainThread:modes:)`), never `DispatchQueue.main`, which is busy when the quit began in a
  main-queue block. CI samples the app's threads if the self-test has not ended after five minutes.
- **Choices** are arranged by `RefineLogic.arranged`: live values first in each group, live groups first in each band,
  bands with nothing to choose last; a value with no results is drawn as small grey text, not a button.
- **A drive that cannot be opened**: the engine keeps why in memory (`attachErr`) and sends it as the drive's state
  detail; the app shows "Couldn't open its index · click to try again" (reason in the tooltip), not the hourglass.
- **All the choices** (More choices): live values show as chips; a group's values with no results fold into "+N"
  (`ChoiceBands.revealed` unfolds one group); bands with nothing to choose become one line, "Nothing to choose now: …".
- **One engine per index:** `laserdotd` takes an exclusive `flock` on `laserdotd.lock` beside the index (it holds
  its pid) before opening it (`daemon.TakeOver`). An older engine that still holds it — left behind by a force quit or
  an update, not answering on the socket — gets SIGTERM, then SIGKILL; otherwise it would keep drives' indexes open.
- **Stopping the engine** (quit, SIGTERM, the shutdown request) finishes what it is writing; if that hangs it leaves
  after 10 seconds anyway (SQLite WAL keeps everything committed), and a second signal leaves at once.
- **Gone files** (`LibraryModel.dropGone`): every 4 s, off the main thread, the first 1,500 results are checked
  for existence; missing ones leave the list and their folders are sent to the engine (`touched`), which re-lists
  them — a safety net for drives whose file events go missing (exFAT).
- **Releases:** CI's app job builds the universal app with the CHANGELOG's version, runs every check and the
  self-test on it, and keeps that disk image (`release-dmg`); `release.yml` (on Linux) publishes exactly that file —
  no second build, about a minute after the check passes.
- **0.1.47 (the owner's redesign, from a mock-up):** Sidebar: This Mac's space (read once, off the main thread),
  each drive's `usedOf` line, `FullBar` (red ≥ 90%, with "Almost full" → Clean Up ▸ Space on that drive), an
  "Indexed" dot or `indexingDetail(under:)` (percent and time left from `status.indexing`); Tools section (Compare
  Places, Clean Up, Drive Health). `DriveHealthView` runs `diskutil info -plist` per mount off the main thread
  (SMARTStatus, MediaName, BusProtocol, SolidState, FilesystemName); nothing is kept. `FilterMenus`: built from all of
  `groups` (chosen values included, ticked from `chosenTokens`; 0.1.48), one Menu per live refine group (first 7; More toggles `allChoices`, which shows the old `ChoiceBands`), kinds as big buttons.
  `ViewBar` holds the sort menu and the view picker (the toolbar keeps Ranges, Review, the inspector).
  `ViewMode.preview` → `PreviewView`: `ZoomImage` (ImageIO thumbnail at the stage's pixel size; double-click loads the
  whole picture at 1:1 in a scroll view; memory only), `MoviePlayer` (AVPlayer, not autoplaying), `Filmstrip`.
  `ActionBar` (K R F C M T via a local key monitor when no text field has the keyboard; outside Review and Clean
  Up); Compare → `FilesCompareView` (≤ 6). Engine op `copies` (`Ld.Copies`): for each path, other indexed files
  with the same folded name and size, across this Mac and the drives; the app asks for the first 400 results
  after each change and shows `CopiesTag`. Rename prefills `suggestedName`. `RelatedStrip` has a by-reason menu.
  `TrayBar` opens into a strip with ✕ per file. Side panel: `Fold` sections (in-memory open state), File has the
  full path and exact bytes; ⋯ menu instead of buttons. `PathCrumbs` maps the shown folder names back to real
  prefixes and follows `in:` on click.
- **0.1.46 (ease of use, the owner chose 15 of 20):** the toolbar's view picker is a menu labelled with the view's name
  (`ViewMode.word`/`symbol`), the sort menu shows its key, the tile slider is in the bottom bar. The subtitle names the
  place only when the sidebar is hidden (`NavigationSplitView(columnVisibility:)`); the side panel's place heading is
  gone, and while Clean Up shows it says "Choose a file to see it here." `ChoiceBands` shows the first live band and
  any with a choice made until More choices (its count includes the folded bands' groups). The sidebar's drive state
  wraps to two lines; empty Saved shows a hint. Where = `whereText` (drive › … › folder), middle-truncated; tables have
  no alternating rows. Junk's scan is always deeper (index first, then the walk); Look Deeper and the "indexed before
  0.1.30" line are gone; Check / Check Again / Check All. Reasons shortened with a tooltip. Dates are plain rows
  (`mergedDates` removed). Move to Trash is a labelled button under Find Similar. A chosen grid tile has a 3-pt
  outline and a tick.
- **0.1.45 (a third code review):** one junk walk at a time (`junkRun`: a new walk stops the running one and waits);
  `JunkProgress` carries `root` (the app takes progress only for the place it walks) and `unreadable` (shown as "may
  be incomplete", with or without finds). `JunkIndexed` reads the disk only after releasing the engine's lock.
  `EmptyOnDisk` and the app's re-check count only plain system files; partial downloads are re-checked for a day's
  quiet before the Trash; junk is moved deepest first. Drive lists (`opened.list`, `junk.list`) are keyed by the
  drive's identity and written only while that drive is attached at that place (`listsHeldNow`); a path on a drive
  that has left is filed nowhere; a list that failed to write stays dirty. `ByOpened` keeps its last order (3 minutes)
  for the next pages. Thumbnails and video frames take the hit's `modified.size` as a version (task id), and
  `fileStamp` adds the device and the change time's nanoseconds. Big & Old pages through every match (up to 100,000;
  by last opened, up to the engine's ordered part) and says what it left. The updater checks the new copy with
  `codesign --verify --deep --strict --all-architectures`, requires the running copy's team when it has one, refuses
  to swap while the app still runs, and reports where both copies are if the rollback fails. `selftest.sh`: the drive
  check fails closed (both lists present, LDPlus seen), `SELFTEST_KEEP` is emptied first and CI uploads screenshots
  only when this run's report exists, settings are saved or the test doesn't run, the LDPlus check comes before the
  clean-up trap, only an image it attached is detached, and an attach failure stops it. Keychain paths are saved one
  per line. `build-ffmpeg.sh` rebuilds unless both tools are there.
- **0.1.44 (a second code review):** the self-test runs with `LASERDOT_ONLY_VOLUMES=/Volumes/LDPlus`
  (`scan.ListVolumes` lists only those), so on the owner's Mac as the CI runner it never lists, indexes or
  screenshots the owner's drives; `selftest.sh` checks the report names no other drive before printing it or any
  screenshot, always restores the app's settings, and replaces `SELFTEST_KEEP` only if it holds an earlier report.
  CI's signing step puts the keychain list back and deletes its keychain (`if: always()`). Junk: a walk error marks
  the folder and its parent not empty; `JunkIndexed` checks an empty folder on the disk (`EmptyOnDisk`: only system
  files) and an empty file's size; a drive's `junk.list` entry must be a local path, a system file or partial
  download by name, a plain file, inside the drive after links; a note for a drive no longer attached is dropped,
  never filed in this Mac's list. The app re-checks each junk item before the Trash (`JunkRecheck`) and shows a
  failed look as failed. Changing the place replaces the clean-up models (`forgetCleanups`; a duplicate clean-up
  that is moving files is kept). `ByOpened` keeps the whole total; past the 50,000 in last-opened order the rest
  follow in search order, and `ordered_up_to` says where the order ends. Select All pages in the list's order
  (`byOpened` when sorted by Last Opened) and says when it stops at 200,000. Quick Look uses the files shown (Groups
  too). Rename All reports failures and keeps the review; its Undo runs off the main thread. Picture and frame
  caches key on the file's stamp (mtime, ctime, size, inode, read off the main thread). `Groups` skips a place the
  query can't run on. Last-opened lists are keyed by the drive's identity as well as the file. `DeleteDriveIndex`
  keeps `views.json`, `checksums.bin` and `history.json`. Builds: `bundle.sh` builds the Swift programs for the
  chips `laserdotd` has (universal: both) and checks every program inside; `build-ffmpeg.sh` builds each chip and
  joins them (`lipo`), and rebuilds when its stamp (version, chips, the script's hash) changes; `make-dmg.sh` fails
  when no disk image was made.
- **Shipping from the owner's Mac** (`app/scripts/ship-local.sh`, the first choice since 2026-12-24): every check of
  `ci.yml` on that Mac (gofmt, vet, `go test -race`, the 300,000-file scale test, the privacy greps, the universal
  build, Swift tests, ffmpeg's protocols, the updater's swap, the self-test via `app/scripts/selftest.sh`, the same
  script CI runs). Then the commit gets the status `local-mac` (pushed first under `local-tested/<sha>`, a name CI
  ignores, because GitHub takes a status only for a commit it has). The release is published before main moves, and
  main is fast-forwarded. On GitHub, `ci.yml`'s `tested` job sees the status and skips everything, and `release.yml`
  stands down for such a commit. The self-test uses its own index and a disk image as the drive, stops only its own
  engine, and puts the app's settings back. `--no-main` tests and marks only, `--no-release` skips the release,
  `--skip-tests` skips the Go and Swift tests.
- **CI speed (0.1.43's follow-up):** one Mac per commit — the engine's macOS tests run at the start of the app job
  (`test` is Linux only). `watchdog` cancels a run whose app job waited 8 minutes for a Mac; `retry.yml` starts it
  again at once, on `macos-latest` again (`macos-15` was tried as a second pool on 2026-12-23: no Mac came sooner, and
  the self-test fails on its smaller screen, which draws 6 rows). The app job
  keeps `app/.build` in the Actions cache (Go's is kept by `setup-go`). `ship.yml`: a branch commit with
  `Ship-when-green: yes` in its message is fast-forwarded to main when its CI passes and released (`release.yml`
  started by `workflow_dispatch`, since a push with the workflow token starts no CI). Documents-only pushes already
  skip the build (`tested`). The universal build stays on the branch: main reuses the branch's disk image for the
  release, so it must be the one built there. **The owner's Mac as the runner** (optional): Settings ▸ Actions ▸
  Runners ▸ New self-hosted runner (macOS, ARM64) on that Mac, then a repository variable `MAC_RUNNER` =
  `["self-hosted","macOS","ARM64"]`. Only pushes use it (never pull requests: the repository is public, and anyone's
  code must not run there); the watchdog stands down. The self-test then runs the app on that Mac (its window, key
  presses, a disk image mounted as LDPlus) for about seven minutes per push. Set up on 2026-12-24 (greyM3, the
  runner in `~/actions-runner`, started at login by `svc.sh`); `gh variable delete MAC_RUNNER` goes back to
  GitHub's Macs.
- **Find Duplicates** (`Duplicates.swift`): `engine.findDuplicates(scope: place token, exactOnly: !similar)` on a
  connection of its own; groups show best first with the engine's keep recommendation (at least one copy always kept);
  Move Copies to Trash runs `cleanupPreview` (dry run, an alert with count and bytes), runs it again after the
  answer (each copy still unchanged, not the kept one), then `trashInBackground` moves exactly those with macOS's own
  Trash call (`FileManager.trashItem`, off the main thread) — so they appear in the Finder's Trash, Put Back works and
  ⌘Z brings them back (0.1.17; before, the engine renamed them into the drive's `.Trashes` itself, which the Finder
  did not always show). Moved copies leave the panel. The self-test finds the fixtures' one picture at four sizes.
- **0.1.34:** Review (toolbar, ⌘R) is a keep/trash/play flow: `reviewTrash` hides the file (`noteGone`), shows the
  next and trashes it with `trashInBackground` (undoable); a refresh keeps the reviewed file on screen by path. Space
  plays a video in place (`InlinePlayer`, AVPlayerView; formats AVFoundation can't play fall back to Quick Look).
  The clean-up lists (Junk, Big & Old, Broken, Unwanted) are a native `Table` (`CleanupTable`, fixed row heights; the
  SwiftUI List measured every row). Engine: while a drive's first index holds its write lock, `applyDrive` no longer
  waits: removals are applied to the in-memory store at once (`hideGone`) and the changes queued (`pending`), applied
  when `streamDrive` finishes.
- **0.1.33:** `LibraryModel.goneLately`: paths trashed, moved or found gone are filtered out of search and load-more
  results for 15 minutes unless back on disk. `refresh()` (toolbar, ⌥⌘R) runs `dropGone(all:)` over every loaded row
  (up to 20,000), then the search and the choices again.
- **0.1.32:** The grid has no SwiftUI tap gesture (on macOS 27 it also fired for clicks the click view handled,
  emptying ⌘-click selections); the click view takes clicks below the tiles when there is no "Load more".
  `LibraryModel.selectionTrace`: when a multi-file selection shrinks, the counts and the app's calling symbols (no
  paths), shown in Report a Problem. The self-test ⌘-clicks through the event queue and moves the pointer after.
- **0.1.31:** A keep-selection refresh asks for as many rows as are loaded (up to 20,000). Junk: `scan(roots:)`
  lists `JunkIndexed` only; `deeper: true` adds the walk; finds are merged off the main thread. Dupes presets set
  `minMB`/`similar`. `moveInBackground` publishes `moving` (done/total/drive), checks Stop and the drive before each
  file. Last opened: `openedDates` (internal/core/opened.go) remembers dates per place — `<drive>/.laserdot/opened.list`
  (paths on the drive), this Mac's beside its index, encrypted/read-only drives in memory only; `ByOpened` answers from
  it and re-reads in the background. `ChoicesArea` passes only the open groups to an `Equatable` `ChoiceBands`.
  `TestDriveScale` (LASERDOT_SCALE=300000, CI's Ubuntu job) times index, search, Select All, choices, Junk, Space and
  Last Opened at an 8 TB drive's scale.
- **0.1.30:** `findJunk` returns no empty folders when its walk was stopped. Clean-up lists draw `shownRows`
  (2,000) rows plus a "…and N more" line. `scan.AddJunkHook`: the walk reports each system file / partial download it
  skips; `junkNotes` files them per place (`<drive>/.laserdot/junk.list`, paths on the drive; this Mac's beside its
  index; none for encrypted drives), saved every 30 s; `JunkIndexed` adds those still there (checked with lstat).
- **0.1.29:** `trashSelected` (⌫ in the grids and list, ⌘⌫, the menu and the bottom bar's **Move N to Trash**) uses
  `trashInBackground` for more than one file. `junk_indexed` (engine `JunkIndexed`: empty files, old partial
  downloads, folders with no indexed child) shows at once; the walk adds system files. `by_opened` (engine
  `ByOpened`: up to 50,000 matches, each one's last-opened read, then a page) backs the Last Opened column
  (`openedOrder`) and Big & Old ▸ Not opened. `wait_change` (engine `WaitChange`, 25 s long poll on the change
  counter) drives `watchChanges` → `refreshIfDue` (15 s while indexing, 2 s otherwise, never within 4 s of input).
  Clean Up replaces `FilesArea` (Review stays an overlay); clicking a Clean Up row's name shows it in the inspector
  (`extraSelected`, `inspect`). The self-test's `scale()` step: 40,000 files (half empty) + 5,000 `._` files; index,
  search, Select All, Junk; checks the longest main-thread stall (< 2 s, `FreezeWatch.takeLongest`) and memory
  (< 1.5 GB).
- **0.1.28:** picture caches are limited by bytes (`pictureCache`, `cachePut` with pixel cost; 120 MB thumbnails,
  120 MB frames, 20 MB icons). Rows call `model.reached(h)` on appear; the last 40 rows load the next page (one at a
  time). `applyTray` uses `trashInBackground` then `moveInBackground`. `activeView` highlights a saved view until the
  words, choices or place change. `FreezeWatch`: a thread pings the main queue every 0.5 s; a wait over 2 s is noted
  (time, seconds, the step last set with `FreezeWatch.mark`) in this Mac's preferences, shown with the version and
  memory in Help ▸ Report a Problem…; `takeLongest()` gives the self-test the longest stall. Update rhythm:
  `Updates.rhythm` (hourly/daily/weekly/off). Signing: with `DEVELOPER_ID` set (CI imports the `DEVELOPER_ID_P12` /
  `DEVELOPER_ID_PASSWORD` secrets), `bundle.sh` signs each piece with the hardened runtime; with `NOTARY_KEY_P8`,
  `NOTARY_KEY_ID`, `NOTARY_ISSUER`, `make-dmg.sh` notarizes and staples the disk image. Without them: ad hoc, as before.
- **Big lists (0.1.27):** published sets, dictionaries and arrays (`chosen`, `keep`, `tray`, `results`) are built
  aside and assigned once — never mutated per item in a loop (each mutation copies the whole collection and
  redraws). `junk_found` takes an offset and returns only new finds (`from`, `total`); removals use a `Set`; clean-up
  lists trash with `trashInBackground`.
- **Calm while indexing (0.1.26):** `refreshStatus` re-runs the search for index changes at most every 15 s and only
  after 4 s without input (`LibraryModel.lastInput`, a local event monitor); `apply` sets `results` once; `Place.mount`
  reads `Place.mounts` (filled from the drive list) instead of the file system. The sidebar shows a spinner beside a
  drive that is indexing or opening, and the subtitle adds "indexing…".
- **Integrity (0.1.25):** `Broken` (engine, from the index: media that is empty, has no record, a video with no
  video track, or no duration); `UnwantedModel` (searches: clips <3 s, height <240, bitrate <300 kbps, screenshots,
  pictures under 160×160 — `internal/query/unwanted_test.go` keeps them valid). Checksums (`checksums.go`):
  `<drive>/.laserdot/checksums.bin` = magic, saved-at, entries (path on the drive, size, mtime, full hash), then a
  SHA-256 of all that; `checksum_save` reads only new or changed files (resumable, saved every minute),
  `checksum_check` re-reads: same size+mtime and a different hash (or unreadable) = damaged; progress and stop like
  junk. About This Drive (`DriveInfo.swift`, a sheet) shows facts, `DriveHistory` (`<drive>/.laserdot/history.json`:
  a snapshot a day, freed bytes per clean-up; Swift Charts; months until full from the last 183 days) and the
  checksum controls.
- **The window (0.1.23):** `NavigationSplitView`: `Sidebar` (places, drives with state/fullness/eject and drops that
  move files there via `moveInBackground`, the place's saved views, the tools) | the detail (`TopArea` = search box +
  choice bands, `FilesArea` with Review/Clean Up as overlays, tray, bottom bar), with `.inspector` = `DetailsView`
  (hidden while an overlay shows; `showInspector` remembered) and `MainToolbar` (view, size, sort, tools, inspector).
  `.navigationSubtitle` = place — count. Empty screens use `ContentUnavailableView`. A folder dropped on the files
  is indexed. Menus: `FileCommands` (Open ⌘O, Open With ▸, Get Info ⌘I, Rename…, Quick Look ⌘Y, Show in Finder ⇧⌘R,
  Copy Path ⌥⌘C, Move to Trash ⌘⌫ — in a text field it deletes to the line's start —, Index a Folder ⇧⌘I), Tools
  (⌘E, ⌘R, ⇧⌘D/J/B/S), View (⌘1–4, ⌥⌘I); `SettingsView` (⌘,) holds update checks, the inspector, and Duplicates' and
  Big & Old's defaults (UserDefaults). The right-click menu (`FileMenu`) follows Finder's order with `OpenWithMenu`.
  The place is remembered only as Everything / This Mac (never a drive's name). `Place.mount(of:)` finds a drive's
  real mount (a namesake is at `/Volumes/<name> 1`). Keys in `MouseCatcherView` and the delete command do nothing
  while Review or Clean Up covers the files.
- **Live results (0.1.22):** junk: `findJunk` reports each find and folder to `ld.junk` (`JunkProgress`); the app
  polls `junk_found` every second on its own connection and stops with `junk_stop`; Move to Trash waits for the end
  or Stop. Duplicates: `compute` calls `run.tick` about once a second from the loop that records reads; during the
  exact pass it publishes `soFar` (same size+samples = likely, same full hash = exact); files are read biggest first.
- **Last opened (0.1.22):** `file_times` (paths → created/modified/opened/added, read from the files, ≤2000 a
  request); the list fills `Hit.opened` for each loaded page (Last Opened column, sorted locally); Big & Old ▸ Not
  opened reads the candidates' dates and keeps those older than the cut-off (no record = never opened).
- **Compare (0.1.22):** `CompareView` sheet per group (frames for videos, pictures otherwise), Keep/Trash per copy,
  Quick Look over the group. Keep/Trash colours are Okabe–Ito blue/vermillion.
- **Messages (0.1.22):** `notice` fades after 8 s; `trouble` (moves that failed, a failed rename) stays with ✕.
  What's New (`WhatsNew.swift`, the bundled CHANGELOG via `Changelog` in LaserdotKit, unit-tested) shows once per new
  version; Help ▸ Keyboard Shortcuts (⌘/); ⌘F focuses the search box.
- **Drive fingerprints (0.1.22):** `fingerprints-<id>.bin`, the id derived from this Mac's key (one file per Mac;
  0.1.19's `fingerprints.bin` is read once); written at most once a minute during a scan (`saveIfDue`), always at
  the end. `TestEachMacKeepsItsOwnFingerprintFile`; `TestManyFilesStayQuick` (20,000 files: index, Space, dates,
  two duplicate scans, with time budgets). The self-test also clicks through the window (`clickThroughWindow`).
- **Dates in the pane (0.1.21):** `facts` shows them under the name (from the `dates` section once read, the hit's
  dates before); Last opened / Added read "Not recorded" when absent; the `dates` section is not repeated below.
  Labels are `.callout` semibold, section titles `.headline`. The bottom bar labels Modified, Created and Opened.
- **Dates (0.1.20):** `scan.FileTimes` reads, for one file when its details are asked: birth time, mtime, ctime,
  last opened (`com.apple.lastuseddate#PS`, macOS) and date added (`getattrlist` `ATTR_CMN_ADDEDTIME` through
  purego). `Details` puts them first as the `dates` section (local time). Never read while indexing (no cost per
  file); atime is not shown (the indexer's own header reads change it). The list has a Date Created column.
- **Space (0.1.20, `SpaceView.swift`):** Clean Up's fourth tab (Tools ▸ Where Is My Space?, ⇧⌘S) uses the engine's
  `storage` op (sizes from the index): the place's folders by size, click to go in, Up to go back.
- **Keep rules (0.1.20):** `DupesModel.apply(.best/.oldest/.newest/.inFolder)` sets one kept copy per group;
  `protect(folder)` keeps every copy in a folder (and `toggle` won't untick them). `minMB >= 1000` unticks Similar.
- **Drive Trash (0.1.20, `DriveTrash.swift`):** sums `<drive>/.Trashes/<uid>` off the main thread (refreshed after
  a clean-up) and offers Open Trash (Finder's); Laserdot+ never empties it.
- **Saved views (0.1.20, `SavedViews.swift`):** words, choices and labels as JSON — a drive's in
  `<drive>/.laserdot/views.json`, This Mac's and Everything's beside this Mac's index; a view outside a drive that
  names a drive (`/Volumes/…`, `volume:`) is refused. The self-test saves one on the test drive and checks this Mac.
- **Rename All (0.1.20):** reads each unclear file's details, previews old → new, renames off the main thread, one
  Undo. Arrow keys in `MouseCatcherView.move`; `DrivesModel` times "opening its index".
- **Drive fingerprints (0.1.19, `internal/core/drivefp.go`):** a drive's duplicate fingerprints are kept in
  `<drive>/.laserdot/fingerprints.bin` (not in its index, whose schema is whitelisted): a binary list (path on the
  drive, size, mtime, hashes) closed by an HMAC-SHA256 with this Mac's key (`fingerprint.key` beside this Mac's
  index, 32 random bytes). A file that fails the check is ignored (re-read), so a forged hash can't make a file look
  like a copy. Saved as the scan goes (every `saveEvery`) and at the end, by temp file + rename; read-only and
  encrypted drives keep none. `TestDriveFingerprintsStayOnTheDrive`.
- **Opening files (0.1.19):** `open` uses `NSWorkspace.OpenConfiguration.addsToRecentItems = false` (no  ▸ Recent
  Items entry); Laserdot+'s own recent documents are cleared at launch and quit. A double click opens the file the
  first click was on (`lastClick`); the details pane has `layoutPriority(-1)` and a flexible frame so it never
  pushes the split.
- **Clicking and the selection box (0.1.18, `Marquee.swift`):** one AppKit view (`MouseCatcherView`) laid over a
  picture view's tiles takes the left button's events (its `hitTest` lets right-clicks, control-clicks, hovering and
  "Load more" through): click, ⌘-click, ⇧-click from an anchor file, double click opens, a drag from empty space or
  an unselected tile draws the box (live, autoscrolling), a drag from a selected tile starts a file drag of the whole
  selection (copy, outside the app). Once clicked it is first responder: ⌫/⌦ trash, Return opens, Space Quick Look.
  It replaced SwiftUI tap gestures, which read the modifier keys late and lost clicks because a tile's view changed
  type when selected (`onDrag` added). `runSearch` waits while the mouse button is down. The self-test sends real
  mouse events to it (click, ⌘-click twice, a drag).
- **Colours (0.1.17, `Palette.swift`):** colour-blind-safe Okabe–Ito, always with an icon beside them. Places
  (Everything, This Mac, drives) are blue: the chosen one filled, the others' icons and fullness bars blue. Kind and
  Type chips wear their kind's colour and icon (`TintedChipStyle`: light fill, border, normal text) — videos
  vermillion, pictures bluish green, sound reddish purple, documents sky blue, folders orange, archives yellow, the
  rest grey; a file type's kind comes from macOS (`UTType`, "mp4" → video). Pills in the search box take the same
  colours. The self-test checks the six colours differ and the types' kinds. The search box has a 2 pt dark frame
  (`primary` at 55%), 2.5 pt places-blue while focused.
- **Review keeps its file selected:** a search landing while Review or What Is This? is open re-selects the file on
  screen (`runSearch`), so its details and suggested name still come.
- **The window (0.1.10):** `TopArea` = search row, `PlacesBar` (a plain strip), and `ChoiceBands` in a scroll view
  whose height follows the bands' measured height (max 260); then the files and `DetailsView` side by side, with
  Review/Duplicates overlaid on both. Nothing selected → `PlaceSummary` (engine counts only). `friendlyPath` /
  `placeParts` turn paths into "Drive › …" / "Home › …"; `FolderCover` asks the engine for four pictures in a folder.
- **Calm choices** (`RefineLogic.compact`): the technical groups (`software`, `column`, `rows`, `codec`, `hdr`,
  `chapters`) show only under More choices.
- **Real-drive tests:** the self-test's drive is an exFAT disk image (like most portable drives): it is indexed by
  itself, a file deleted on it outside the app must leave the list, and its file names must not appear on this Mac.
  Engine tests cover a second engine taking over, a drive pulled out while attached, and opening a drive while this
  Mac's index holds the writer lock.
- **What Is This?** (`LibraryModel.startSweep`): `sweep` holds the listed files with unclear names; review mode walks
  `reviewItems` (the sweep, else the results). `suggestedName` builds a name from the selected file's details;
  `rename` moves it within its folder (a free name; undoable) and tells the engine.
- **UI pass 2:** `ModeHeader` (shared by the covering modes), the Tools menu in `TopArea`, drive fullness bars in
  `PlacesBar`. The self-test shoots `dark.png` (NSApp in dark aqua). English only for now (the owner's call).
- **Duplicates' size limit:** `DupesModel.minMB` (default 100, remembered) adds `fsize:>NNmb` / `fsize:>Ngb` to the
  place's token in the scope given to `findDuplicates`; smaller files are never read.
- **Clean Up** (`Cleanup.swift`): tabs Duplicates (`DupesModel`), Junk (`JunkModel` → engine `junk` op →
  `core.FindJunk`, a walk of the drive's mount / this Mac's roots / every place) and Big & old (`BigOldModel`, a search
  `fsize:>… before:…y -kind:folder`). Chosen files go through `trashPaths` (Trash, undoable) after an alert.
- **Progress and drive health:** `LibraryModel.indexingText` (percent from the engine's done/total, time left from
  the rate since the run began); `DrivesModel.showInfo` (About This Drive); `DrivesModel.notAnswering` when a drives
  request has been out for 12 s.
- **Live duplicates:** `FindDuplicates` stores the groups found so far in `dupeFound` — `likely` groups (same size
  and quick hash) right after the quick pass, then `groupsOf` after the exact and image passes; `dupes_found` returns
  them. The panel polls it and `status.dupes` (step, done/total, current file) every 1.2 s, with Stop (`dupes_stop`).
