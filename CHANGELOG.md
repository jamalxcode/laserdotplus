# Changelog

What's new in each version, in plain words. A new `## x.y.z` section is released when CI passes on main.

## 0.1.52

- **Windows: updates itself, like the Mac.** Tools ▸ Check for Updates… tells you when a newer version is out
  (Laserdot+ looks once a day; Tools ▸ Look for updates changes that). **Install and Relaunch** downloads it from
  GitHub, checks it is Laserdot+, Windows asks for permission once, and the new version opens. This version you
  install by hand; the next ones it installs itself.
- **Drives (Mac and Windows): an index on a drive keeps no extra files.** Laserdot+'s index on a drive no longer uses
  a memory-mapped side file, which can stall a slow SD card (on Windows the whole card stopped answering), and
  nothing is left behind when a drive is pulled out.
- **Windows: pictures show again** on PCs where Windows changed how it hands files over. On Windows Insider builds
  whose own video and PDF readers are broken, videos and PDFs keep their icons.
- **Windows: the icon from 0.1.51** (its Windows installer didn't come out then).

## 0.1.51

- **Windows: the Mac app's icon** — in the taskbar, Alt+Tab, the title bar, the Start menu and Settings ▸ Apps.

## 0.1.50

- **Windows: a drive that stops answering no longer hides every drive.** An SD card whose reader got stuck kept the
  whole list of drives from loading. Now each drive is given two seconds; one that doesn't answer is shown as
  "Not answering · take it out and put it back in" (click it for what to do), and the others show as usual.
- **Windows: gentler on slow drives.** Drives are checked for changes less often when reading them takes long, so a
  big SD card is not read without a break.

## 0.1.49

**Laserdot+ for Windows** (Windows 10 or 11, 64-bit): the same engine and the same window as on the Mac.

- **Install:** download `LaserdotPlus-Setup.msi` and run it (it is not signed yet: More info → Run anyway). It adds
  a Start menu entry and two Windows Firewall rules that keep the engine off the internet; the engine will not start
  without them. Uninstall from Settings ▸ Apps.
- **Browse:** places and drives on the left, search with suggestions (Tab or → fills one in), the drop-downs and kind
  buttons, list or grid with pictures, help when nothing is found, Select All, Ctrl+Z.
- **Details:** a photo's place with a Map ↗ link, a video's frames, what a folder holds, related files, Find Similar
  by look, place, length…, a clearer name for a file named like IMG_1234, what several chosen files share.
- **Clean Up:** duplicates (keeps the best copy), junk, big and old files, broken files, odd ones out, unclear names
  and Compare Places. Files go to the Recycle Bin, never deleted, and Ctrl+Z brings them back.
- Not yet on Windows: self-update (install a newer version over it), review mode, saved views, drive checksums and
  range sliders.

The Mac app is unchanged.

## 0.1.48

- A kind you choose (Images, Videos…) stays in the row as a ticked button, and the drop-downs keep their ticks.
  Click it again to take it off.

## 0.1.47

A new look: drives on the left, the files in the middle, their details on the right.

- **Sidebar:** All Places, This Mac and each connected drive, with how much is used ("583 GB of 994 GB used"),
  a green "Indexed" dot or how far indexing has got and how long is left. A drive over 90% full turns red, with a
  link to its biggest folders. Compare Places, Clean Up and Drive Health are at the bottom.
- **Drive Health:** what each disk reports about itself (healthy, failing, or not reported — many USB drives don't
  say), how it is connected, SSD or hard disk, file system and space.
- **Filters as drop-downs:** Folder, Date, Size, Camera… each lists what you can choose, with counts; the kinds are
  big buttons (Photos 2,491 · Videos 183); More shows every choice as before; Clear filters.
- **Sort and view bar:** "Sort: Date modified" on the left; List · Thumbnails · Contact sheet · Groups · Preview.
- **Preview:** the chosen file big in the middle — a picture (double-click for full size, to check it is sharp), a
  video that plays — with a strip of the files under it; ← → step through them.
- **Action bar** under the files: Keep, Rename, Find Similar, Compare (up to six side by side), Mark for Review and
  Move to Trash, each with its key (K R F C M T) and, for several files, how many and how big.
- **"2 copies"** on a thumbnail when a file with the same name and size is elsewhere on this Mac or a drive.
- **Rename** offers a name from the file's date and place; Return takes it.
- **Review tray** opens into a strip of its files; take any one back out. "Clear" is now "Empty List".
- **Side panel:** parts that fold (File with the full path and exact size, Photo, Video, Dates, Frames, Related
  files), a ⋯ menu, and Related files can be narrowed (Same shoot, Same place, Looks alike, Beside it).
- **Clickable path** at the bottom ("LDPlus › Movies › 2024"): click a folder to see its files. Undo is beside it.

## 0.1.46

Easier to use, from a look at the app's own screens:

- **The toolbar says what its buttons do:** the view is a menu with its name ("List", "Thumbnails"…), the sort shows
  its order ("Modified"), and nothing is cut off. The tile size slider moved to the bottom bar, beside the tiles.
- **"Everywhere" is said once**, in the sidebar (the window title adds the place only when the sidebar is hidden).
- **One row of choices** above the files at first; More choices opens the rest.
- **Drives say their state in full**, on two lines if needed, without a spinner squeezed in.
- **Where** shows the drive and the folders ("T5 EVO › Trips › 2023"), shortened in the middle.
- **No empty stripes** below the last file.
- **Clean Up:** the counts show in one place (the side panel no longer repeats them while Clean Up is open); one
  Check / Check Again button, and Junk always goes through every folder after showing what the index knows; shorter
  reasons, whole on hover; and "tick the files you want to move to the Trash" when nothing is ticked.
- **Dates each on their own row** in the side panel.
- **Move to Trash is named** and sits apart from Open and Show in Finder.
- **A chosen tile shows clearly:** a bold outline and a tick.
- **Saved explains itself** when empty: "Save a search here to come back to it".

## 0.1.45

Fixes from a third code review:

- **Clean Up ▸ Junk:** a download that went on since the look is never moved to the Trash; a folder that holds a
  folder named like a system file (`.DS_Store`) is not "empty"; empty folders inside empty folders go in one
  clean-up; folders that couldn't be read are said ("there may be more junk there"), even when junk was found; a look
  at one drive never mixes with a look still ending at another; and looking no longer holds up indexing on a slow
  drive.
- **Big & Old** looks at every match (up to 100,000) instead of the first 5,000, and says when some weren't looked at.
- **Pictures** shown for a file update when the file changes, while it is on screen.
- **What Is This? ▸ Rename All:** files whose details couldn't be read are said, and after a partial rename the
  review keeps only the files still to do.
- **Select All** never mixes two orders when the sort changes while it runs.
- **Last Opened:** the next pages of a list reuse its order (no second read of every file), dates that couldn't be
  saved are saved later, and a drive's dates are never written to another drive at the same place, nor to this Mac.
  The same for junk notes.
- **Updates:** the new version's signature is checked before it is installed (and must be the same developer's when
  the running copy has one); the update never replaces a copy that is still running; and a failed swap says where
  both copies are.
- **For the owner's Mac as the test machine:** no screenshot from an earlier run can be uploaded, the drive check
  fails closed, the app's settings are never lost, an LDPlus drive that isn't the test's is never ejected, keychain
  paths with spaces are put back, and a test drive that won't attach stops the test.


Fixes from a second code review:

- **Clean Up ▸ Junk is safer.** A folder is offered as empty only when it really is, read from the disk (not when the
  index hasn't reached its files yet, and never when it can't be read), and each item is checked again right before
  it moves to the Trash: a folder that got files since stays. A drive's junk list can no longer point at files
  outside that drive, or at files that aren't junk. A look that fails says so instead of "No junk here".
- **Clean Up follows the place.** Choosing another drive forgets the lists found for the last one.
- **Select All says when it stops** (at 200,000 files) and follows the list's order, Last Opened included.
  **Last Opened order** no longer drops files past the first 50,000: they follow in the usual order, and it says so.
- **Quick Look** previews the file you chose in Groups, not the first one in the list.
- **Rename All** says which files couldn't be renamed and keeps them in the review; its Undo no longer freezes the
  window on a slow drive.
- **Pictures and video frames** shown for a file that was replaced or edited are the new ones, not the old.
- **Groups** for a folder on one drive no longer fail because another drive lacks it.
- **Deleting a drive's index** keeps its saved views, checksum list and history.
- **Privacy:** a drive that leaves while its junk notes are being saved never has them written to this Mac, and
  last-opened dates of one drive are never shown for another at the same place.
- **Intel Macs:** the whole app, its ffmpeg included, is now built for both Intel and Apple silicon (before, only the
  engine was).
- **For the owner's Mac as the test machine:** the self-test sees only its own test drive (never the drives plugged
  into that Mac), checks that before any screenshot is kept, and puts the app's settings back. Its test of the
  updater no longer puts a copy of Laserdot+ in the Trash at every run (AppCleaner popped up each time).

## 0.1.43

Fixes from a code review (safety first):

- **Duplicates are checked harder before they go.** A copy is compared with the copy you keep, byte for byte, right
  before it moves to the Trash, and one replaced by another file since the scan is left alone. A fingerprint
  remembered from an earlier scan can no longer make two different files look the same.
- **Your choices stay.** Keep choices made while a scan runs, and the protected folder, are no longer reset when the
  scan ends. Files in the protected folder never go to the Trash.
- **Similar pictures and videos are grouped only when each looks like every other one**, not in a chain (A like B,
  B like C, but A not like C).
- **Undo says what couldn't go back** (another file in its place, the drive gone). The clean-up tray keeps what could
  not be moved, to try again. Moving one file to the Trash no longer waits on a slow drive in the window.
- **Drives:** two drives with the same name, format and size no longer share an index kept on this Mac; a drive
  swapped for another at the same place is noticed; a damaged encrypted index is reported, never written over; a
  decrypted working copy left by a crash is deleted.
- **Damage protection:** a damaged fingerprint list is shown as damaged (and kept aside when you save again), and two
  checks can't run over each other.
- **Smaller fixes:** a drive that could not be indexed by itself is tried again after five minutes; saved views don't
  cross between drives while switching; a failed change no longer moves the watcher past it; one drive's error no
  longer holds the others' updates; Stop ends a long read at once; a slow video is stopped, not left running; the
  engine no longer keeps a waiting task per closed connection; a package that can't be fully read shows "+" and is
  measured again; an update cleans up after itself and puts the old app back if the new one can't go in.

## 0.1.42

- **A picture's place opens in Google Maps.** When a photo says where it was taken, the side panel shows the place
  at the top, under Where, short ("29.376, 47.977": click it for the files taken nearby) and a small **Map ↗** link that opens Google Maps at
  that spot in your web browser. Nothing is sent unless you click it, and then your browser tells Google the place;
  Laserdot+ itself still goes online for nothing but updates.

## 0.1.41

All twelve fixes from a third review:

- **One way of writing dates everywhere:** "14/12/26 06:25" (day/month/year, 24-hour time), and "Today 06:25" for
  today, in the list, the side panel, the bottom bar and What These Have in Common.
- **A folder you open is a pill** ("In Photos ✕") in the search box, not its whole path. The folder's summary says
  "7 files · 229 KB" (no more "in 0 folders") and "Changed 12/12/26 to 14/12/26"; a list of folders has no "Zero KB".
- **Space lists each plugged-in drive** beside this Mac's folders, and this Mac's folders by their Finder names.
- **Said once:** with several files selected and the side panel open, the bottom bar shows just the count (the panel
  has the Trash button).
- **The clean-up tray says what it holds:** "1 file for the Trash · 30 bytes", and its button says what it does
  ("Move to Trash…", "Move…" or "Do Both…").
- **Clean Up and Review look like Ranges** in the toolbar and show when they are on.
- **What Is This?** shows Rename All and "R rename" only when there is a name to suggest, and says why when there
  isn't.
- **What These Have in Common:** the facts' names read clearly; their values are in grey.
- **The side panel's "space you could free"** shows what any look found, and before that one line and one button.
  Look reads only the index; duplicates have their own Find.
- **The contact sheet shows pictures and videos only**, with a line saying how many other files the list has.
- **One Done for all of Clean Up**, beside its tabs.
- **Clearer empty screens:** "No files match" for a search that finds nothing, and "Reading your drives… 1,200 files
  so far" instead of a blank list while drives are read.

## 0.1.40

More fixes from a second review:

- **Said once, not three times.** The number of files is in the bottom bar only (no longer in the title or the side
  panel). With a file selected and the side panel open, the bottom bar no longer repeats the file's details. Dates
  that are the same show once: "Created 12 Dec 06:24, also modified, added to folder".
- **Nothing cut off in the list:** Size shows "30 bytes" whole; Where shows the folder's name (point at it for the
  whole path). The first place in the sidebar is now called **Everywhere**.
- **Choices that make sense:** "No sound" counts only videos and songs without sound, not every picture and
  document. In a group where a value is chosen already, the title says "Kind, or": clicking another value adds it.
  The arrow that opens a folded band is bigger.
- **Clean Up and Review have their names** in the toolbar.
- **Smaller thumbnails to start with** (more fit in the window), and a range measure with one value or none is a line
  of words under the charts instead of a chart of its own.

## 0.1.39

Fixes from a review of the whole app:

- **Clean Up has three tabs:** Duplicates, Space and **Worth a Look**. Worth a Look puts Junk, Big & Old, Broken,
  Unwanted and Odd Ones in one place: a row of reasons with what each found, and **Look at All** to look for every
  one at once. The sidebar now lists only places; the toolbar has one Clean Up button.
- **Choices fold to one line** per band: click a band's icon to see all of it. During Review the choices and ranges
  are hidden, so the file gets the room.
- **The list fits the window:** no sideways scroll bar. Date Created and Last Opened start hidden; right-click the
  column headings to show them (sorting by one shows it).
- **Nothing selected, the side panel shows the space you could free here:** duplicates and each Worth a Look reason,
  with Show to open the list.
- **Suggested names only from real details:** when a photo was taken, its title, the camera, the artist or album.
  A file with none of these keeps its name (no more "2026-12-12.png" from the day a file was copied).
- **Links look like links** in the side panel. **Find Similar ▸** is a button there too, beside What These Have in
  Common. The Ranges button has its name on it.
- Smaller things: with nothing ticked the button says "Move to Trash" (not "Move 0 files (Zero KB)"); Refresh is in
  the View menu only (⌥⌘R); related files wrap in a grid instead of scrolling sideways.
- **Faster on drives:** related files on a drive use only the picture fingerprints already saved there and read no
  pictures.

## 0.1.38

- **Range sliders** (the Ranges button in the toolbar, or ⌘5): size, length, date and picture height as bars of how
  many files fall where. Drag across the bars to keep only those files — "the cluster of 40–50 minute videos", "last
  spring", "everything over 1 GB" — or click one bar. The range becomes a pill in the search box, like any choice.
  Point at a bar to see what it holds.
- **What These Have in Common** (right-click several files, or the button in the side panel): everything they share —
  kind, type, folder, camera, lens, artist, album, codec, resolution, the day or month they were taken, about the same
  length or size, the same place — each with a tick and the number of files it finds here. Untick what doesn't
  matter, then Show Files.
- **Find Similar ▸ by…:** choose how — By Look (pictures that look alike), From the Same Shoot (same camera, same
  day), Taken at the Same Place, By Length, By Size (within 10 %), By Name (the same name without copy numbers,
  versions and words like "final": "holiday 2019 (1)" finds "Holiday 2019 final"), or By Type, Size and Date as
  before. A file that can't be compared that way says why.

## 0.1.37

- **Click a detail to see more like it.** In the side panel, a file's camera, lens, artist, album, codec, resolution,
  length, size in pixels, dates, place on the map and folder are links: click one to see every file that shares it.
  ⌘-click adds it to what you have already typed.
- **Groups replace the timeline** (⌘4): the files under headings by month, year, folder, kind, resolution, artist,
  album, camera, genre or file type, each with how many files and how much space. Click a heading to fold it; Show
  All lists all of a group's files.
- **What's in this folder:** select a folder and the side panel sums it up — how many files and folders, how big, the
  kinds inside, the dates it spans, its main cameras or artists, and its biggest files. Each line is a link.
- **Odd Ones Out** (Clean Up and the Tools menu): files that don't fit their folder — a video among photos, an SD
  video among 4K ones, a file twenty times bigger or smaller than the ones beside it. Nothing is ticked; you choose.
- **Related files** under the preview: pictures beside it that look alike, photos from the same shoot or place, songs
  from the same album or artist, videos of the same length, and the files next to it — each saying why. Click one to
  go to it.
- **Looks Like This** (right-click a picture): pictures that look like it, wherever they are, closest first. It
  compares for a few seconds at a time; **Keep Looking** compares more. Pictures already compared are remembered the
  way Find Duplicates remembers them (a drive's on the drive).

## 0.1.36

- **Plain words find what is inside files too.** Typing a singer, an album, a song's title, a camera, a lens or an
  author finds the files that carry it, even when the name doesn't say it. Those come after the files whose names
  match, with a note such as "Artist: Fairouz" saying why they are there.
- **The letters you typed are in bold** in every name found, so you see at a glance why each file is in the list. A
  file found by a close spelling says "Close spelling".
- **Size and length in words:** "over 1 gb", "under 500 mb", "longer than 2 hours", "shorter than 30 seconds",
  "vertical", "horizontal".
- **Word completion and suggestions while typing**, with how many files each finds: start a word and the rest of it
  shows in grey ("kind:vi" → "deo") — press **Tab** or **→** to fill it in. The row under the search box offers
  everything it could be ("fair" → Artist: Fairouz 12): click one, or ↓/↑ to pick and Tab or Return; Esc hides them.
- **When nothing is found, it says what to leave out:** buttons such as "Without “kind:video” — 4 files" take that
  part away in one click.
- **Find Similar** (right-click a file): files like it — a video or song of about the same length, a photo from the
  same day, otherwise the same type and a similar size from around the same time.
- **Compare Places** (Tools menu): which files are only on this Mac, only on a drive, or on both (matched by name and
  size), within what the search box finds — with the total size, to see what a backup is missing or what is safe to
  remove.

## 0.1.35

- **A smaller, simpler app.** Code left over from Laserdot (the ⌥Space search tool) that Laserdot+ never used is gone:
  reading the text inside documents and the names inside zip files in the background, typing hints and suggestions,
  folder exclusions, "more like this", the timeline, batch rename, and the `laserdot` command-line tool. The engine no
  longer spends time reading documents nobody searches, and the files it kept for that are deleted on first launch.
  Nothing you see in the window changes.

## 0.1.34

- **Review is the quick way through a drive.** A Review button in the toolbar (⌘R) shows the files one at a time:
  **K** keeps it and shows the next, **T** (or Delete) puts it in the Trash right away and shows the next (Edit ▸ Undo
  brings it back), **Space** plays a video right there in the window (other files open in Quick Look), **M** marks it
  to move later, ← → step back and forth.
- **Long clean-up lists stay smooth.** Junk, Big & Old, Broken and Unwanted now use the Mac's own table, so tens of
  thousands of finds scroll without freezing the window. Click a row to see it, Space ticks it, double-click opens it.
- **Deletes show at once, even while a drive is still indexing.** Before, a file moved to the Trash waited behind the
  drive's first index (which can take hours on a big drive). The engine now takes it out straight away and saves the
  change once the index is done.

## 0.1.33

- **Refresh button** in the toolbar (and View ▸ Refresh, ⌥⌘R): checks every file shown against the disk, takes away
  what was deleted or moved, and searches again.
- **Deleted files stay gone.** While the engine was busy (indexing a big drive), the list's own refresh could bring
  back files you had just moved to the Trash. Files that left the list are now kept out until the engine has caught up;
  one put back from the Trash (⌘Z) shows again.

## 0.1.32

- **⌘-click in the grid keeps every file you pick.** On newer macOS, the grid's "click empty space to deselect" also
  caught clicks on the files, a moment later, and emptied the selection as soon as the pointer moved. It is gone; a
  click in empty space still clears the selection.
- Help ▸ Report a Problem… also says what made a selection of several files smaller (counts and the app's own step
  names only — never a file's name), in case anything else ever does.

## 0.1.31

- **⌘-click picks stay picked.** While a drive was indexing, the list refreshed itself every 15 seconds and cut back
  to its first 500 files: files you had ⌘-clicked further down vanished, and Move to Trash left them out. A refresh now
  keeps every row you had loaded.
- **Junk is instant on any drive:** it lists what indexing noted (empty files and folders, unfinished downloads,
  .DS_Store and ._ files) at once. **Look Deeper** walks every folder too — for a drive indexed by an earlier version.
- **Find Duplicates presets:** Quick (files over 1 GB, exact copies), Thorough (over 100 MB, look-alikes too),
  Everything (every file). The size and look-alike settings are still in the same menu for a mix.
- **Moving files to a drive shows progress, with Stop.** If the drive is unplugged midway, Laserdot+ says so; files not
  yet moved stay where they were.
- **Last opened in the Sort menu**, with a tick and the toolbar saying so; the list says when it is reading the dates.
  The dates are remembered — on the drive itself for a drive — so the next sort is instant (and checked again quietly).
- **Calmer window:** the filter choices redraw only when they change; long lists no longer ask macOS for the same
  file-type icon row after row.

## 0.1.30

- **Important fix — stopping Clean Up Junk early.** A walk stopped partway could list folders it had not finished
  reading as "empty folders" (ticked, like all junk), including folders full of media. A stopped walk now offers no
  empty folders at all. (Nothing was deleted by Laserdot+ — it only ever moves to the Trash — but check your Trash if
  you moved junk to it after a Stop, and put back any folder that isn't empty.)
- **No freeze after Stop**, however many finds: clean-up lists draw at most 2,000 rows (a line says how many more);
  all of them are still counted, ticked and moved together.
- **Junk is faster from the start:** the system files (.DS_Store, ._…) and unfinished downloads that indexing skips are
  now noted as it passes them — kept on the drive itself for a drive — so Junk lists them at once.

## 0.1.29

- **Delete in bulk, visibly:** ⌘-click files one by one (or drag a box, or ⇧-click a range), then press ⌫ — or use
  the **Move N to Trash** button that now shows in the bottom bar whenever several files are selected. Many files go
  to the Trash in the background (Edit ▸ Undo puts them back). ⌫ also works in the list view whatever has the keyboard.
- **Clean Up Junk shows results at once:** empty files and folders and old partial downloads come straight from the
  index; the walk of the drive goes on for the hidden system files (.DS_Store, ._…), with Stop.
- **Last Opened, over the whole drive:** sorting by the Last Opened column orders every matching file, not just the
  ones loaded; Big & Old ▸ Not opened looks through them all too.
- **Clean Up sits in the files' place**, like another place, with the inspector beside it: click a file's name in a
  list to see it there (the box still ticks it).
- **Calmer with busy drives:** the engine now says when the index changed, instead of being asked every 3 seconds.
- **Select All works on big lists:** a refresh in between no longer cancels it, and no longer shrinks a large selection
  to the files loaded so far (found by the new large-folder test).
- Tested at scale: every build now indexes 40,000 files, searches, selects all and runs Junk, and fails if the window
  ever stalls for 2 seconds or memory passes 1.5 GB.

## 0.1.28

- **Uses much less memory.** Pictures and video frames kept for quick redrawing are now held to about 260 MB in all
  (they were counted, not measured — the app reached about 1 GB), and macOS can empty them when memory runs short.
- **The list keeps going as you scroll** — no more stopping at 500 with "Load more" (the button stays for the keyboard).
- **The tray's Apply runs in the background**, so a tray of thousands of files doesn't freeze the window.
- **Saved views stay highlighted** in the sidebar while they are shown.
- **Help ▸ Report a Problem…**: if the window ever stops answering for more than 2 seconds, Laserdot+ notes when, for
  how long and in which step (never a file's name); copy it from there to send it.
- **Settings ▸ Look for updates**: as soon as they are out, once a day (the default), once a week, or only when you
  ask.
- Ready for a Developer ID: once the certificate and notarization keys are added to the project, builds are signed and
  notarized by themselves (no more right-click ▸ Open the first time).

## 0.1.27

- **Clean Up Junk no longer freezes on a big drive.** Ticking tens of thousands of finds one at a time froze the window
  (20 seconds and more on an 8 TB drive, until it had to be force quit). Finds are now ticked in one go, the engine
  sends only what is new each second instead of the whole list, and Move to Trash runs in the background — the
  window stays free however many files there are.
- The same fixes for Find Duplicates' Keep choices, the clean-up tray's Mark / Unmark, and removing trashed files from
  Junk, Big & Old, Broken and Unwanted.

## 0.1.26

- **No more beachball while a new drive is indexed.** The list was rebuilt every 3 seconds while files kept arriving,
  which froze the window and stopped it scrolling on a big drive. Now it refreshes at most every 15 seconds, never
  while you scroll or click, and updates its rows in one go. The drive's place is no longer asked of the disk on every
  redraw.
- While a drive is being indexed, a spinner shows beside it in the sidebar, and the window's subtitle says "indexing…".

## 0.1.25

- **Broken Files** (Tools, Clean Up ▸ Broken): pictures, videos and songs that can't be what they say — empty,
  unreadable, a video with no picture, or no length (often a copy that stopped). Found from the index in a moment.
- **Probably Unwanted** (Clean Up ▸ Unwanted): clips under 3 seconds, tiny or very low-quality videos, tiny pictures
  and screenshots, to look through. Nothing is ticked and nothing moves by itself.
- **Protection against damage (bit rot)** in About This Drive: **Save Fingerprints** reads every file once and keeps a
  fingerprint of each on the drive; **Check for Damage** reads them again and lists any file whose contents changed
  while its size and date stayed the same. It can be stopped and continued; edited and missing files are counted apart.
- **The drive's history** in About This Drive (now a window): a chart of how full it has been, "full in about N
  months" at this rate, and what clean-ups freed — kept on the drive itself, noted once a day while it is plugged in.

## 0.1.24

- The sidebar and the inspector start a little narrower, so the sidebar, the files and the inspector all fit even in
  the smallest window (the sidebar's edge was cut off).

## 0.1.23

- **A Mac window, laid out like Finder.** Places, drives and saved views are in a **sidebar** (each drive with its
  state, how full it is and an ⏏ eject button; the clean-up tools below); the file's preview and details are in an
  **inspector** on the right (toolbar button, ⌥⌘I); the view, sort and tools are in the window's **toolbar**; the
  window's subtitle says where you are and how many files.
- **A File menu like Finder's:** Open (⌘O), **Open With ▸**, Get Info (⌘I), **Rename…**, Quick Look (⌘Y), Show in
  Finder (⇧⌘R), Copy Path (⌥⌘C), Move to Trash (⌘⌫), Index a Folder (⇧⌘I); a **Tools** menu with What Is This?,
  Review, Find Duplicates, Junk, Big & Old and Where Is My Space?. The right-click menu follows Finder's order, with
  Open With and Rename.
- **Settings… (⌘,):** automatic update checks, the inspector, and the default sizes and choices for Find Duplicates
  and Big & Old (remembered).
- **Drag and drop:** drop a folder on the window to index it; drag files onto a drive in the sidebar to move them there
  (after asking; Edit ▸ Undo puts them back; the window stays free while big files are copied).
- Empty screens in macOS's own style; selection and the search box's focus follow your accent colour (System
  Settings ▸ Appearance). The window remembers its view, sort, inspector and Everything / This Mac.
- Fixes: ⌫, Space and Return no longer act on the files hidden behind Review or Clean Up; last-opened dates are read
  once per file, not on every refresh while a drive indexes; a drive's Trash and saved views are found even when two
  drives share a name.

## 0.1.22

- **Results while it works.** Clean Up Junk lists what it finds as it walks the drive, with how many folders it has
  looked through, the one it is in, and **Stop** (what was found stays; empty folders are known at the end). Find
  Duplicates now shows matches every second while it reads — the biggest files first, so the copies that free the
  most space show first — likely copies, then confirmed ones as they are read whole.
- **Last opened, everywhere it helps:** a **Last Opened** column in the list (click to sort), and Big & Old can look
  for big files **not opened** for 1, 2 or 5 years ("Never opened" when macOS has no record).
- **Compare** in Find Duplicates: a group's copies side by side, big, with their details; Keep/Trash on each; Play in
  Quick Look goes through them one after another. Keep and Trash marks are now blue and vermillion
  (colour-blind safe) with their icons.
- **Problems stay until you dismiss them** (e.g. "3 could not be moved"), with an ✕; other messages still fade.
- **What's New** after an update, and **Help ▸ Keyboard Shortcuts** (⌘/) — and **⌘F** puts you in the search box.
- A drive's Trash line says the free space now and after emptying ("120 GB free now → 168 GB").
- Saved views: right-click to **Rename…**, **Move Left** or **Move Right**.
- Faster and safer on big drives: a drive's fingerprints are written once a minute while a scan runs (and at the end),
  in a file of this Mac's own — two Macs using the same drive no longer undo each other's work.
- Removed code nothing used any more.

## 0.1.21

- **The dates show at the top.** Under the file's name, with its kind, size and place: Created, Modified, Last
  opened and Added to folder (and when its name or tags changed). Last opened and Added say "Not recorded" when macOS
  has no record (a file never opened from Finder or an app, or copied by a tool that does not record it). The bar at
  the bottom names them too ("Modified …  ·  Created …  ·  Opened …").
- **Bigger, bolder titles** in the details pane: each fact's name and each section's title.

## 0.1.20

- **Every date a file carries.** The details pane starts with a Dates section: created, modified, last opened and
  added to its folder (as macOS records them on the file), and when its name or tags last changed; a picture's or
  video's own date (taken, recorded) stays in its section. The list has a Date Created column (click to sort).
- **Where is my space?** (Tools, ⇧⌘S, or Clean Up ▸ Space): the place's folders biggest first, measured from the
  index; click a folder to go inside, Up to come back, right-click to show it in Finder or list its files.
- **Keep, for every group at once** (Find Duplicates ▸ Keep): the best quality, the oldest or the newest copy, or the
  copy in a folder you choose; and **Never Touch a Folder…** keeps everything in it. Choosing "Larger than 1 GB"
  unticks Similar pictures and videos (the slow part; tick it again if you want it).
- **A drive's Trash:** with a drive chosen and nothing selected, the right pane says how much is waiting in the drive's
  Trash, with **Open Trash** (the space is freed when Finder empties it — Laserdot+ never deletes).
- **Saved views:** the bookmark after the places saves the current words and choices; a drive's views are kept on
  that drive and come back whenever it is plugged in.
- **What Is This? ▸ Rename All to Suggestions**, after a preview; one Undo puts every name back.
- In the pictures: **← → ↑ ↓** move the selection. A drive slow to open its index shows for how long. VoiceOver reads
  the tiles and choices.

## 0.1.19

- **A drive's second duplicate scan takes moments.** What a scan learns about a drive's files (their fingerprints)
  is now kept on that drive, in its `.laserdot` folder — never on this Mac — so the next scan reads only new or
  changed files, and a scan you stopped or quit goes on where it was. The file is signed by this Mac: one it did not
  write (another Mac's, damaged or forged) is ignored and the files are read again.
- **A double click opens the file you double-clicked**, even if the files moved between the two clicks (the details
  pane no longer pushes the files over when you select one).
- **Privacy: files opened from Laserdot+ are not added to  ▸ Recent Items**, and Laserdot+ keeps no recent
  documents of its own.

## 0.1.18

- **Clicking and drag-selecting work like Finder** in the thumbnails, contact sheet and timeline: a click selects a
  file, ⌘-click adds or removes one, ⇧-click selects a range, a double click opens. Drag from empty space (or from a
  file that isn't selected) to draw a box that selects what it touches; hold ⌘ to add to what is selected. Drag a
  selected file to take all the selected ones to Finder or Mail.
- After clicking a file: **⌫** (or ⌘⌫) moves the selection to the Trash (⌘Z puts it back), **Return** opens it,
  **Space** shows it in Quick Look.
- The files no longer shift under the mouse while you click or drag (a refresh waits until you let go).

## 0.1.17

- **Colours a colour-blind eye can tell apart.** The places (Everything plugged in, This Mac, each drive) are blue,
  and the kinds and file types under them each wear their own colour with an icon: videos vermillion, pictures green,
  sound purple, documents sky blue, folders orange, archives yellow. A file type (MP4, TXT…) takes its kind's colour,
  and the chosen ones keep their colour as pills in the search box.
- **The search box stands out:** a darker, bolder frame, blue while you type in it.
- **Duplicates moved to the Trash now show in the Trash.** They go through macOS's own Trash, as Finder does, so they
  appear in the Dock's Trash (a drive's under its name), Put Back works, and Edit ▸ Undo (⌘Z) brings them back.
  Copies moved by 0.1.15 or earlier are in the drive's hidden `.Trashes` folder: in Finder, Go ▸ Go to Folder… (⇧⌘G)
  and type `/Volumes/<drive name>/.Trashes`, then drag them to the Trash (or back).
- What Is This? started right after changing the choices no longer loses the first file's suggested name (the new
  search coming in cleared the selection).

## 0.1.15

- **Duplicates show as they are found.** Files of the same size whose start, middle and end match appear within
  moments as "Probably the same file", while they are read whole to make sure; confirmed copies and similar pictures
  replace them as each step finishes. A strip shows the step, how many files are done of how many, and the file being
  read, with **Stop** (what was found so far stays). Move to Trash waits until the copies are confirmed.
- A file's details no longer stay empty after a brief hiccup talking to the engine: they are asked for again.

## 0.1.14

- **Progress you can read.** Indexing shows how far along it is and roughly how long is left
  ("Indexing Home · 40% · about 3 min left").
- **About This Drive** (right-click a drive): how full it is, its format, its state, how many files are indexed, the
  size of its index and where it is kept, and when its files were last checked.
- **A drive that stops answering is named.** If the drives don't answer for a while (asleep, a bad cable), the bottom
  bar says so in orange, and the window keeps working.

## 0.1.13

- **Clean Up.** Tools ▸ Find Duplicates (⇧⌘D), **Clean Up Junk** (⇧⌘J) and **Big & Old Files** (⇧⌘B) open one screen
  with three tabs for the current place:
  - **Junk** — the files macOS and Windows leave in folders (.DS_Store, ._ files, Thumbs.db), downloads that never
    finished (untouched for a day), empty files and empty folders; all ticked, untick what to keep.
  - **Big & old** — files larger than 100 MB · 500 MB · 1 GB · 5 GB that nobody has touched for 1, 2 or 5+ years,
    biggest first; nothing ticked, you choose.
  - **Duplicates** — as before.
  Each shows how much space you free and moves the chosen files to the Trash after a preview (Edit ▸ Undo).

## 0.1.12

- **Find Duplicates only where the space is.** A **Larger than** choice (Any size · 10 MB · 100 MB · 1 GB, 100 MB to
  start, remembered) limits the comparison to big files; smaller ones are never read, so a big drive is done far
  sooner.

## 0.1.11

- **A calmer window, second pass.** One **Tools** menu (What Is This?, Review, Find Duplicates — with their shortcuts)
  instead of three buttons, so the search box keeps its width; Review, What Is This? and Duplicates share one header
  with Done. The list drops the Kind column (the icon says it) and always shows the full date; grid tiles show a
  video's length, a picture's size or the file size, with a light outline when selected. Drives in the places strip
  show how full they are and their state as an icon; the choice bands lose their tinted boxes; the right pane's
  bars take colours; the bottom bar shows the size of what's listed and a drive's free space. In Duplicates the whole
  row switches Keep / Trash, the mark and its word side by side.
- **Details for every picture.** A picture with no camera details showed nothing in the right pane (its details were
  lost on the way); now they show, and What Is This? can suggest a name for it.
- **What Is This?** (⌘E, or the button by Review) goes through only the files whose names say nothing — IMG_1234,
  VID_20240812_183011, DSC00042, untitled 3, a long id — one at a time, big, with K keep, T trash, M move, and a
  **suggested name** built from the file itself: its date (when the photo was taken), its title or camera, a video's
  resolution and length — "2023-08-14 Apple iPhone 12 Pro 1080p 0m42s.mp4". R (or the button) renames to it;
  Edit ▸ Undo puts the old name back.
- **The test drive is exFAT** (like most portable drives) and every change is checked on it before release: a file
  deleted on it outside Laserdot+ must leave the list, a pulled-out drive must leave cleanly.
- **Calmer choices.** Technical choices — what a file was made with, a data file's columns and rows, codec, HDR,
  chapters — wait under More choices instead of showing by default.

## 0.1.10

A tidier window:

- **The files get the room.** The top area is only as tall as its choices (no empty band above the files), and the
  places — everything plugged in, This Mac, each drive — are a strip of their own instead of looking like a filter.
- **Review and Duplicates use the whole width**, instead of half the window beside an empty pane.
- **The right pane says what's here** when nothing is selected: how many files, how big, what kinds, the biggest
  folders, and the duplicates found, with Find Duplicates one click away.
- **Paths read like Finder's**: "T5 EVO › Movies › 2023 › clip.mp4", "Home › Pictures …" — no system folders.
- **Folders show what's inside** in the grid (up to four of their pictures), and the contact sheet gives documents a
  compact line instead of a big card.
- **Clearer words**: "1 file", "2 groups", no "bpp" in Duplicates, one clear Keep/Trash per copy, and messages in the
  bottom bar go away by themselves. Slightly larger text in the choices and softer band colours. Duplicates and Review
  sit apart from the view controls.

## 0.1.9

- **Find Duplicates.** File ▸ Find Duplicates… (⇧⌘D) or the Duplicates button finds copies of the same file in the
  current place — exact copies and, if you like, the same picture or video saved at another size or quality. The
  best copy of each is marked to keep (click to change); **Move Copies to Trash** shows how much space you free,
  previews, and moves the rest to the Trash. Nothing is deleted, and a group is skipped if a kept copy changed.
- **One View menu.** The view, Review, Quick Look and Clear Filters are now in macOS's own View menu (there were two).

## 0.1.8

- **Files deleted in Finder leave the list on drives too.** Some drives (exFAT ones, like most portable drives) don't
  always tell macOS what changed, so a file deleted in Finder could stay listed. Laserdot+ now also checks every few
  seconds that the listed files are still there, drops those that are gone, and has the engine re-read their folders.

## 0.1.7

- **The T5 EVO stuck on "Opening its index…" — found and fixed.** An old copy of Laserdot+'s engine, left running
  after a force quit or an update, still held the drive's index, so the new one waited for it for ever. A new engine
  now stops any old one on the same index before it starts, and an engine asked to stop never lingers more than
  10 seconds, even if a drive stopped answering.
- **All the choices, compact.** With More choices open, the choices that give nothing right now fold into a small
  "+N" after each group (click it to see them), and the bands with nothing to choose at all fold into one short line
  at the bottom ("Nothing to choose now: Camera · Artist · …"). A drive still opening no longer fills the top.
- **Updates are found even if Laserdot+ stays open.** The daily look for a new version used to happen only when
  Laserdot+ started; a copy left open for days never saw one. It now looks once a day while it runs, too.

## 0.1.6

- **Choices you can't pick shrink.** With More choices open, a choice that gives no files right now is small grey
  text instead of a full button; it grows back into a chip as soon as it applies. What you can pick comes first: in
  each group, then in each band, and bands with nothing to pick move to the bottom.
- **A drive that can't be opened says so.** Instead of "Opening its index…" for ever, it reads "Couldn't open its
  index · click to try again", with the reason when you point at it.

## 0.1.5

- **A drive opens straight away, and the window never freezes waiting for it.** Opening a drive's index (the T5 EVO
  stayed on "Opening its index…") no longer waits for Laserdot+ to finish reading this Mac's home folder, which can
  take many minutes the first time; and the window no longer locks up (and refuses to quit) when the engine is slow
  to answer. Quitting can no longer hang on its own answer either (it could, after an update or from the self-test).
- **A drive shows up at once, with an hourglass while it gets ready.** A drive whose index is still opening (or that
  is being indexed for the first time) appears straight away in the places and, once chosen, in the search box — with
  an hourglass and what it is waiting for ("Opening its index…"); its files appear by themselves when it is ready.
- **A new icon:** a little ship firing its laser across a starry sky.
- **Laserdot+ updates itself.** When a newer version is out, **Install and Relaunch** downloads it from GitHub,
  replaces this copy (the old one goes to the Trash) and opens the new one — no download page. Laserdot+ looks once a
  day (turn it off in the View menu); it asks GitHub only for the version and the update, and sends nothing about you
  or your files.

## 0.1.4

- **The chosen drive shows in the search box.** Pick a drive (or This Mac) and it appears as the first pill in the
  search box, with a drive icon; ✕ on it, or clearing the search, goes back to everything plugged in.
- **Drag to select in the picture views.** In the grid, contact sheet and timeline, drag across the files to select
  them with a box, as in Finder (⌘ or ⇧ adds to what is selected). Dragging a selected file still drags it out.

## 0.1.3

- **The files take the centre of the window.** A few lines at the top to search (the search box, the view and sort,
  then the places and choices), a slim pane on the right with the preview and the file's details, and a bottom bar
  about the selected file — its name, kind, size, date and details, and its full path. Drag the edges to make the
  top area or the right pane bigger or smaller.
- **The list follows Finder:** a file deleted, moved away or renamed outside Laserdot+ leaves the list (or changes)
  by itself within a few seconds, and new files appear — on this Mac and on drives.
- **Quitting is instant:** no more spinning beachball for a few seconds — the window goes at once and the engine
  finishes saving on its own.

## 0.1.2

- **Laserdot's compact choices are back:** the filters sit above the files as shaded bands of chips with counts
  (kind, type, folder, size, date, resolution, length, camera…), a few rows high, with **More choices** for the rest.
  Click a chip to narrow, ⌥-click to leave it out; chosen ones become pills in the search box (✕ takes one out).
- **Places on top, as in Laserdot:** the left pane is gone — Everything plugged in, This Mac and each drive (with how
  far its index has got) are a band over the files; right-click a drive to eject, index or unlock it.
- **Select All** (the status bar's "Select all N", or ⌥⌘A): every file in the place — choose a drive first to select
  the whole drive, then review it, add it to the tray or move it to the Trash.
- With one file selected, the status bar shows its **full path** (select it to copy).
- **Check for Updates…** in the Laserdot+ menu: it asks GitHub for the latest version number — nothing else is sent —
  and, if there is a newer one, opens its page so you can download it. Tick **Check for Updates Once a Day** to have
  it ask by itself (off unless you turn it on). It is the only part of Laserdot+ that goes online.

## 0.1.1

- Review mode fits any window size: the preview takes the room left, so Keep, Trash and Move always show.
- The contact sheet's frames fit the row, and the search box no longer slides off the toolbar when the thumbnail size
  slider shows.

## 0.1.0

- **First version of Laserdot+:** one window to review the files on this Mac and every drive plugged in.
- **Sidebar:** the places (everything plugged in, This Mac, each drive with its state, space and an Eject button) and
  filters with counts for everything the files on screen have — kind, type, folder, size, date, resolution, length,
  codec, camera, artist, author, a data file's columns…
- **Four views:** a list, thumbnails, a contact sheet (eight frames per video) and a timeline by month.
- **Details panel:** a large preview that flips through a video under the pointer, twelve frames across it, and
  everything read from the file — tracks, languages, subtitles, HDR, camera, place, title, author.
- **Review mode** (⌘R): one file at a time, ← → K T M, into a **clean-up tray** applied with one confirmation and one
  Undo. Move to Trash (⌫) with Undo (⌘Z), Quick Look (Space), Show in Finder, Copy Path.
- **Drives index themselves** when plugged in; **private by design:** what Laserdot+ knows about a drive stays on that
  drive. No network at all, no AI.
