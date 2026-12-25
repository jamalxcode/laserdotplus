# Laserdot+ — design

A Mac app with one window for reviewing a large collection of files on whatever drives are plugged in: see quickly
what a file is when its name doesn't say, clear out junk, remove duplicates to save space. No menu-bar icon, no
global hotkey: it opens and quits like any app. Built on Laserdot's engine (`jamalxcode/laserdot-go`).

## Ground rules

1. **Privacy:** what the app knows about a drive's files stays on that drive (below).
2. **No network, no AI.** One exception, asked for by the owner: updates. The bundled helper asks github.com for the
   latest release's version (on request, or daily — on by default) and, on Install and Relaunch, downloads that
   release's disk image from GitHub, checks it, puts the old copy in the Trash, moves the new one in and reopens.
   Nothing about the user or their files is sent; the app and the engine have no network code.
   A photo's "Map ↗" (0.1.42) is not an exception: it hands a Google Maps address to the web browser when clicked.
3. **Never deletes:** everything goes to the Trash or a folder, after a preview, with Undo.
4. **Never waits on a disk:** a sleeping or slow drive never freezes the window. Nor on the engine: a slow request has a
   connection of its own, and status is asked one request at a time; opening one drive's index never waits for
   another index's work.
5. **Only what's plugged in:** a drive appears when connected and disappears when ejected.

## Privacy

1. Each drive keeps everything about itself on itself, in `.laserdot` at its top: the index of names and details,
   thumbnails and frames (later phases), duplicate fingerprints (later phases), histories, saved views, settings.
2. This Mac's own disk works the same way: its index is on this Mac's disk, in the app's own folder.
3. Nothing about files is written anywhere else: logs carry no names or paths; no search history, recent files or
   window contents are kept; the app's settings hold only the view mode, sort and thumbnail size.
4. Thumbnails are made by the app (ImageIO, PDFKit, macOS's video reader, the bundled ffmpeg) and kept in memory:
   macOS's Quick Look thumbnails would be kept in a system cache on this Mac.
5. Read-only drives can't hold an index: theirs is kept on this Mac only until the drive is ejected, then deleted.
   They are indexed only when asked. Such an index is matched to its drive by the volume's own UUID, so two drives
   alike in name, format and size never share one. An encrypted drive's decrypted working copy left by a crash is
   deleted at the next check.
6. Optional passphrase per drive (the engine's encrypted drive index).
7. What the app can't control: opening a file in another app may add it to that app's or macOS's Recent lists.
8. A photo's place has a "Map ↗" link (the owner: "a url that opens google maps via a browser, not an app ... links
   short"). It sits at the top of the side panel, under Where, beside the place to three decimals (which finds the
   files taken nearby). Only a click opens it, in the web browser (an installed Maps app is passed over), which then
   tells Google that place; Laserdot+ makes no request.

## The window

Centred on the files (the owner: "the focus to be on the files being reviewed and looked at and arranged, with other
functions surrounding it"): a few lines at the top to search, the files in the middle, a slim right pane with the
preview and details (a summary of the place when nothing is selected), a bottom margin about the selected file; the top area is as tall as its choices, the right pane is resizable; places are a strip of their own.

Over the files, as in Laserdot: the places band (Everywhere, This Mac, each drive with its state; right-
click a drive to eject, index or unlock it) and Laserdot's compact choice bands (every choice the current files have, with counts; several in a group mean any of them;
chosen ones — and the chosen drive — are pills in the search box) · the files (a list with
sortable columns, or thumbnails; videos flip under the pointer) · the details panel (a large preview, a 12-frame
storyboard for videos, and everything read from the file: tracks, languages, subtitles, chapters, HDR, camera, GPS,
author, the app that made it, a data file's columns). Search box in the toolbar (plain words or the engine's
filters: `res:4k`, `kind:video since:30d`, or words: "over 1 gb", "longer than 2 hours"…); plain words also find a
file's details (artist, camera…), matched letters show in bold with a note when a detail matched, suggestions with
counts appear while typing, and a search that finds nothing offers what to leave out. Right-click ▸ Find Similar;
Tools ▸ Compare Places (only on A, only on B, on both). Clean Up has three tabs: Duplicates, Space, Worth a Look
(junk, big and old, broken, probably unwanted, odd ones out); the sidebar holds places only; with nothing selected the
side panel shows the space each clean-up could free here. Click, ⌘-click, ⇧-click select; right-click acts on the selection.

## Status

- 0.1.0: Phase 1 complete; from Phase 2 the contact sheet, timeline, review mode and the clean-up tray (brought
  forward from Phase 3, since review mode feeds it).
- 0.1.37: browsing — details as links, groups, a folder's summary, related files, Looks Like This, Odd Ones Out.
- 0.1.38: range sliders, What These Have in Common, Find Similar ▸ by….
- 0.1.39: the review's fixes — Clean Up in three tabs (Worth a Look), folded choices, a list that fits, the space to
  free in the side panel, names suggested only from real details, related files on drives from saved fingerprints.
- 0.1.40: the second review's fixes — each fact said once, nothing cut off in the list, choices that fit the files,
  named toolbar buttons, smaller tiles, one-value ranges as words, screenshots checked against what was found.
- 0.1.41: the third review's twelve fixes — one date style (dd/MM/yy HH:mm), folder pills, drives in Space, the
  tray and toolbar in plain words, What Is This? only with a suggestion, one Done for Clean Up, media-only contact
  sheet, clearer empty screens.
- 0.1.42: a photo's place, under Where, links to Google Maps in the browser ("Map ↗"). Released 14 December 2026.
- 0.1.43: a code review's fixes — duplicates compared byte for byte before they move, drives known by their volume
  UUID, damaged indexes and checksum lists reported, Undo that names what couldn't go back. Released 23 December 2026.
- 0.1.44: a second code review's fixes — junk checked on the disk before it goes, clean-up lists that follow the
  place, Select All and Last Opened that never drop files silently, the whole app built for Intel too.
- 0.1.48: a chosen kind stays as a ticked button.
- 0.1.47: the redesign — drives with fullness and health, filters as drop-downs, Preview with a filmstrip,
  an action bar with keys, copies tags, clickable path, folding side panel.
- 0.1.46: easier to use — named toolbar buttons, one row of choices, one Check button, plain dates, clearer
  selection.
- 0.1.45: a third code review's fixes — downloads in progress never trashed, Big & Old over every match, update
  signatures checked, drive records written only to their own drive.
- Since 0.1.43: built and tested on the owner's Mac (`ship-local.sh`, the CI runner), GitHub's Macs only as fallback.
- Next: folder covers, tabs, places (GPS groups), saved views (on their drive); then Phase 3.

## Phases

1. **The window** (0.1): sidebar with places, drives and filters; list and thumbnails; details panel with storyboard;
   Open, Show in Finder, Copy Path, Quick Look, Move to Trash with Undo; drives indexed by themselves; the privacy rules.
2. **Review:** contact sheet, groups (by month, folder, kind, camera… — replaced the timeline in 0.1.37), places (GPS groups), folder covers, review mode (← → with keep/trash/move
   keys into a tray), saved views and tabs (stored on their drive).
3. **Clean-up:** junk finder, names that say nothing + suggested names from the file's details, smarter duplicates
   (whole folders, the same film in several qualities, photo bursts, songs), the clean-up tray (dry run, one
   confirmation, one Undo).

## Windows (being built)

A Windows version, offered as its own download beside the Mac one (the owner: "i want laserdot+ windows version,
done seperately as a different download on repo readme"). The same engine; a native Windows window (C#, WinUI 3)
talks to it over the same socket and protocol. The same rules, with what Windows changes:

1. **No network:** a Windows program cannot take network access away from itself. The installer adds two Windows
   Firewall rules (`LaserdotPlus-engine-no-network`, in and out) that block `laserdotd.exe`; the engine checks at
   start that a connection out is refused and will not run otherwise. The firewall does not filter loopback
   (127.0.0.1), so a service on the same PC is reachable; the internet and the local network are not. The engine
   still has no network code (`internal/netcheck`).
2. **Where things are kept:** this PC's index in `%LOCALAPPDATA%\laserdotplus` (never synced to another computer);
   a drive's on the drive in `.laserdot`, with its paths written with "/" so a drive indexed on a Mac reads on
   Windows and back.
3. **Drives:** the drive letters other than the system drive and network drives, named by their label, told apart
   by their volume serial number and GUID.
4. **Never deletes:** the Recycle Bin, without a dialog.
5. **Logs:** Windows paths (`C:\…`, `\\server\…`) are hidden in the crash log like Mac paths.
6. **Reading never gets in the way:** people's files are opened with full sharing, so a rename or delete in
   Explorer never fails while the engine reads one.

7. **Indexing your folder:** the first time, the user folder is indexed, without `AppData` (programs' data and
   caches, as `~/Library` is left out on a Mac).
8. **Pictures** are decoded by the app itself, in memory, for the details panel: Windows' thumbnail cache would keep
   a copy of them on the PC (the same rule as Quick Look thumbnails on a Mac).

**The window:** one window, as on the Mac. Left: All Places, This PC and each connected drive (its state, space
used; a writable drive is indexed by itself when plugged in; right-click: About, Index, Unlock with its passphrase,
Eject). Middle: the search box (suggestions with counts while typing; Tab or → fills in the first), what is chosen as
pills (✕ takes it out), a drop-down per choice (Folder, Type, Resolution, Camera… with how many files; up to seven,
then "More" shows every choice as rows by family; Alt-click leaves a value out; Clear filters), the kinds as big
buttons, list or grid (tile size slider), the sort (a column's title sorts by it), and the files, loaded 500 at a time
as you scroll; videos' pictures change under the pointer. Nothing found: the parts to leave out, each with how many
files it finds. Right: the chosen file's picture, Map ↗ for a photo's place (opens Google Maps in the browser, only
when clicked), its dates and every detail the engine read (a value with a filter is a link to the files that share
it), a video's frames, Find Similar by look, shoot, place, length, size, name or type, the name its details suggest
for an unclear name, the related files; for a folder, what it holds; with several files chosen, what they have in
common (untick what doesn't matter, Show Files). Below: the count and size, the chosen file's path, Select All Files
(up to 200,000). Enter opens, Delete moves to the Recycle Bin, Ctrl+Z puts them back (or undoes a rename), Ctrl+C
copies paths, Ctrl+1/2 list/grid. The Mac's words are said as Windows says them (Recycle Bin, File Explorer, This PC,
Ctrl+). Settings hold only the view, sort and tile size. Pictures, frames and PDF pages are decoded by the app in
memory (never Windows' thumbnail cache; CI fails on the shell's thumbnail calls).

**Clean Up (Windows):** Tools ▸ Clean Up opens a window with seven tabs for the place chosen in the main window —
Duplicates (Quick, Thorough or Everything; progress and Stop; keep the best, oldest or newest copy, or click a copy to
keep it or let it go; every group keeps one; a dry run skips a group whose kept copy changed, then a question, then
the Recycle Bin), Junk (system files, unfinished downloads, empty files and folders, ticked), Big & Old (size and
years untouched, nothing ticked), Broken, Odd Ones Out, Unclear Names (each with the name its details suggest; Rename
All) and Compare Places (only on one, only on the other, on both). Ctrl+Z in the main window puts the last files moved
back from the Recycle Bin, or the last names back.

Not yet on Windows: file IDs (hard links are counted as copies, and a renamed file is read again instead of being
recognised); folder watching uses polling until `ReadDirectoryChangesW` is added; review mode, the tray, saved views, drive
checksums and range sliders.

**Installing on Windows:** an MSI (`windows/installer/LaserdotPlus.wxs`, WiX 5), not signed: for everyone on the PC,
in Program Files, with a Start menu entry. It adds the two firewall rules that block `laserdotd.exe` (in and out), so
the engine's network block holds; uninstalling removes the app and the rules, and leaves the index and the drives'
indexes. Installing the same or a newer version replaces the old one. CI builds it on the owner's PC and installs a
separate test copy (its own name and rule names), checks the files, the Start menu entry, the rules and
`laserdotd --check-network`, and uninstalls it. A release adds that tested installer as `LaserdotPlus-Setup.msi`.

**Updates on Windows** (the owner: "build the windows updater like the mac one"): as on the Mac. Tools ▸ Check for
Updates… and Look for updates (as soon as they are out, once a day — the default —, once a week, only when asked).
The bundled `laserdotplus-update-check.exe` (`windows/UpdateCheck`) is the only Windows code that uses the network:
one HEAD request to github.com for the latest version; on Install and Relaunch the app runs a copy of it from the
temporary folder, which downloads that release's `LaserdotPlus-x.y.z-Setup.msi` from GitHub (redirects to GitHub's
hosts only), checks its upgrade code and version, says "ready"; the app closes, the helper runs the installer
(Windows asks for permission once; the installer replaces the old version) and opens Laserdot+ again. It sends
nothing about the user or their files.
