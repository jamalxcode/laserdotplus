# Laserdot+

A Mac app for reviewing a large collection of files — movies, pictures, documents — on this Mac and every drive
plugged in. See what a file is when its name doesn't say, clear out junk, and remove duplicates to save space.

**[⬇ Download Laserdot+ (latest version)](https://github.com/jamalxcode/laserdotplus/releases/latest/download/LaserdotPlus.dmg)**
— macOS 14 or later, Intel or Apple silicon · [what's new and all versions](https://github.com/jamalxcode/laserdotplus/releases)

**[⬇ Download Laserdot+ for Windows](https://github.com/jamalxcode/laserdotplus/releases/latest/download/LaserdotPlus-Setup.msi)**
— Windows 10 or 11, 64-bit (Intel/AMD) · in releases from the next version on

- **One window, three parts:** drives on the left, the files in the middle, everything about the chosen file on the
  right. The left side shows This Mac and each connected drive with how full it is ("583 GB of 994 GB used"), a green
  "Indexed" dot or how long indexing has left, a red bar and a link to the biggest folders when a drive is over 90%
  full, and the tools (Compare Places, Clean Up, **Drive Health** — whether each disk says it is healthy).
- **Filters as drop-downs** (Folder, Type, Resolution, Length, Camera…, each with counts), the kinds as big buttons
  (Videos 183 · Images 2,491; a chosen one stays ticked), "+ More" for every choice, and Clear filters.
- **Five ways to look:** a list with sortable columns, big thumbnails (videos flip through under the pointer), a
  contact sheet (a strip of frames per video), groups (by month, folder, kind, resolution, camera, artist… with how
  many files and how much space), and **Preview** — the file big in the middle with a strip of files under it; videos
  play, double-click a picture for full size, ← → step through.
- **An action bar** for the chosen files: Keep K · Rename R · Find Similar F · Compare C (up to six side by side) ·
  Mark for Review M · Move to Trash T, with how many files and how big. Rename offers a name from the file's date
  and place. A **"2 copies"** tag marks files with a same-name, same-size copy elsewhere.
- **The side panel** folds into parts — File (with the full path and exact size), Photo, Video, Dates, Frames,
  Related files (narrow them to the same shoot, same place, looks alike, beside it). A **clickable path** at the
  bottom opens any folder above the file; Undo sits beside it.
- **Where a photo was taken:** at the top of the side panel, under Where, a short place ("29.376, 47.977" — click it
  for the files taken nearby) and **Map ↗**, which opens Google Maps at that spot in your web browser (only when you
  click it; Laserdot+ itself sends nothing).
- **Browse by what files share:** click any detail in the side panel (a camera, an album, a codec, a date, a place) to
  see every file like it (a folder becomes a pill like "In Photos" in the search box); select a folder to see what's in it; related files under the preview (the same shoot, the
  same album, pictures that look alike).
- **Explore what's there:** range sliders over size, length, date and picture height (drag across the bars to keep
  only those files); **What These Have in Common** for several files; and **Find Similar ▸** by look (pictures that
  look alike, wherever they are), shoot, place, length, size or name.
- **Review, one file at a time:** K keeps it, T moves it to the Trash at once (Edit ▸ Undo brings it back), Space
  plays a video right in the window, M marks it for the review tray (open it to see the files, take any back out),
  ← → step back and forth.
- **What Is This?** goes through the files whose names say nothing (`IMG_1234`, `Untitled`…) and suggests a name from
  what is inside — when a photo was taken, its title, the camera, the artist or album; R renames. When there is
  nothing to go on, it says so rather than make a name up.
- **Clean Up**, in three tabs: **Duplicates** (exact copies, similar pictures, re-encoded videos — only the big files
  if you like, shown as they are found), **Space** (where it goes, on this Mac and each drive plugged in), and **Worth a Look** — junk, big and old files,
  broken files, probably-unwanted ones and odd ones out (a video among photos, an SD video among 4K ones), with Look at
  All. With nothing selected, the side panel shows how much each could free (Look reads only the index). Nothing moves until you confirm after a
  preview; files go to the Trash, and Undo puts them back.
- **A search that helps:** plain words find names and what is inside files (an artist, an album, a camera…), the
  letters that matched in bold and a note saying why a file is there; size and length in words ("over 1 gb", "longer
  than 2 hours"); word completion as you type (the rest of the word in grey — Tab or → fills it in) and suggestions
  with how many files each finds; when nothing is found, what to leave out; **Find Similar**
  from any file; and **Compare Places** — which files are only on this Mac, only on a drive, or on both.
- **Filters with counts:** every choice the files on screen have — kind, type, size, date, resolution, length, codec,
  camera, artist, author… Tick several; the counts follow.
- **Protect a drive:** a checksum list on the drive notices files damaged by bit rot, and a short history says how
  fast it fills.
- **Drives index themselves** when you plug them in, and are searchable while they are read.
- **Private by design:** what Laserdot+ knows about a drive is kept on that drive, and nowhere else. This Mac keeps
  only its own index. No network, no AI — except **updates** (and a Map ↗ link you click, which your browser opens): Laserdot+ asks GitHub for the latest version (once a day, or when
  you choose Check for Updates…) and, when you click Install and Relaunch, downloads it from GitHub and replaces itself.
  Nothing about you or your files is sent.

Built on the engine of [Laserdot](https://github.com/jamalxcode/laserdot-go). See `docs/design.md` for the design,
`docs/how-it-works.md` for how it works, `docs/design-ideas.md` for the ideas and where each stands, and
`docs/design-conversation.md` for what was asked and decided.

## Install

[Download the disk image](https://github.com/jamalxcode/laserdotplus/releases/latest/download/LaserdotPlus.dmg)
(always the latest version), open it, and drag Laserdot+ to Applications. The first time,
right-click Laserdot+ → Open (the app is not notarized). **Laserdot+ ▸ Check for Updates…** tells you when a newer
version is out; **Install and Relaunch** updates Laserdot+ in place.

**Windows:** [download the installer](https://github.com/jamalxcode/laserdotplus/releases/latest/download/LaserdotPlus-Setup.msi)
and run it (Windows may warn that the publisher is unknown: More info → Run anyway; the installer is not signed). It
installs Laserdot+ for everyone on the PC with a Start menu entry, and adds two Windows Firewall rules that block its
engine from the network; the engine checks them and will not start without them. Uninstall it from Settings ▸ Apps;
that removes the rules too. **Tools ▸ Check for Updates…** tells you when a newer version is out (Laserdot+ looks
once a day; Tools ▸ Look for updates changes that); **Install and Relaunch** downloads it from GitHub, Windows asks
for permission once, and the new version opens.

## Build

```bash
app/scripts/build-go.sh
(cd app && swift build && LASERDOTD=$PWD/build/go/laserdotd swift test)
VERSION=0.1.0 app/scripts/bundle.sh && app/scripts/make-dmg.sh out/LaserdotPlus-0.1.0.dmg
```

To test, merge and release from your own Mac (no waiting for GitHub's Macs): add a `## x.y.z` section to
`CHANGELOG.md`, commit, then run `app/scripts/ship-local.sh` on the branch. It runs every check CI runs, the
self-test included, marks the commit tested on GitHub so CI doesn't test it again, fast-forwards `main` and
publishes the release. It needs Xcode, Go, Python 3 and the GitHub CLI signed in (`gh auth login`).

CI tests every push on the owner's Mac (a self-hosted runner, set with the repository variable `MAC_RUNNER`) in
about 4 minutes; without it, on GitHub's Macs. `gh variable delete MAC_RUNNER` switches back. On that Mac the
self-test sees only its own test drive (`LASERDOT_ONLY_VOLUMES`), never the drives plugged in, and keeps no report or
screenshot that names another; its test of the updater leaves nothing in the Trash.
