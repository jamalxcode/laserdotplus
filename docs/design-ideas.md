# Design ideas

The ideas offered while designing Laserdot+, the owner's answers, and where each stands. Done ones say the version.

## First ten (the owner's answers in brackets)

1. **A proper main window** — sidebar, files, details panel; an ordinary app [yes; no menu bar, behaves like an app].
   *Done 0.1.0.*
2. **Browse drives that aren't plugged in** (an offline catalog) [no: only what's plugged in, indexed automatically].
   *Not doing.* Drives index themselves when plugged in (0.1.0).
3. **A filter sidebar** with every relevant choice and counts [yes]. *Done 0.1.0*; became Laserdot's compact choice
   bands above the files in 0.1.2 (the owner's request).
4. **Views made for media** [yes to all]:
   - contact sheet — *done 0.1.0*;
   - photo grid with a zoom slider — *done 0.1.0*;
   - timeline — *done 0.1.0* (by modified date; by date taken: later);
   - places, grouped by GPS position (no map: maps need the internet) — *next*.
5. **A collection health page per drive** [no need]. *Not doing.*
6. **"What's not backed up"** across drives [not chosen yet].
7. **A duplicates workspace with side-by-side compare** [not chosen yet; see 17].
8. **Organize by rules** (move/rename by details) [not chosen yet; see 15].
9. **Compare two folders or drives** [not chosen yet].
10. **A full details panel and saved views** [yes]: details panel — *done 0.1.0*; saved views — *done 0.1.20*; tabs — not yet.

## Second ten (built on the owner's goals: tell what a file is when the name doesn't say; clear junk; remove duplicates)

11. **Review mode** (← → with keep/trash/move keys) [yes]. *Done 0.1.0*; in 0.1.34 the main way through a drive (K
    keep, T trash at once with Undo, Space plays in place, M move later).
12. **See inside a video without opening it** — a 12-frame storyboard, snippets on a key [yes]. *Storyboard done
    0.1.0*; three-second snippets with sound — later.
13. **Folders that show what's inside** — a cover of four thumbnails, what it holds, its dates [yes]. *Done 0.1.10*
    (four of its pictures).
14. **Find names that say nothing** (`IMG_1234`, `VID_…`, `Untitled`, `download (3)`) [yes]. *Done 0.1.11*
    (Tools ▸ What Is This?).
15. **New names from what's inside the file** (date taken + camera; title + year + resolution) [yes]. *Done
    0.1.11* (R renames, Undo renames back).
16. **Junk finder by category** (empty files, unfinished downloads, lock files, used installers, broken media,
    torrent leftovers, old screenshots) [yes]. *Done 0.1.13* (Clean Up ▸ Junk: system files, unfinished downloads,
    empty files and folders); broken and probably-unwanted files 0.1.25.
17. **Smarter duplicates** (whole folders, the same film in several qualities, photo bursts, songs) [yes]. *Partly*: exact
    copies, similar pictures and re-encoded videos (0.1.9), results as they are found (0.1.15), Quick / Thorough /
    Everything (0.1.31); whole folders, bursts and songs not yet.
18. **Space map of each drive** [no need]. *Not doing.*
19. **Clean-up tray** [yes]. *Done 0.1.0* (review mode feeds it).
20. **Drives in the sidebar** with progress, space, Eject and settings [yes]. *Done 0.1.0*; in 0.1.2 they moved to the
    places band over the files (the owner's request). Per-drive settings later.

## Asked for since

21. **Check for updates** [asked for]. *Done 0.1.2* (version number from GitHub only; the browser downloads).
22. **Select the whole drive** [asked for]. *Done 0.1.2* (Select All in a drive's place).
23. **Laserdot's compact choice bands instead of the sidebar list** [asked for]. *Done 0.1.2.*
24. **The selected file's full path in the status bar** [asked for]. *Done 0.1.2.*
25. **Places over the main window, as in Laserdot** [asked for]. *Done 0.1.2* (the sidebar became a band).
26. **The list follows changes made in Finder** [asked for]. *Done 0.1.3.*
27. **The files at the centre: search on top, a slim right pane, a bottom bar about the selected file, resizable
    panes** [asked for]. *Done 0.1.3.*
28. **The chosen drive as a pill in the search box** [asked for]. *Done 0.1.4.*
29. **Drag to select in the grid, contact sheet and timeline** [asked for]. *Done 0.1.4*; Finder's click rules 0.1.18.
30. **Updates install themselves** (Install and Relaunch) [asked for]. *Done 0.1.5*; daily check while open 0.1.7;
    how often is a setting 0.1.28.
31. **A drive still opening shows with an hourglass** [asked for]. *Done 0.1.5.*
32. **Unavailable choices shrink, a clearer order** [asked for]. *Done 0.1.6*; folded into "+N" 0.1.7.
33. **Files deleted in Finder leave the list** [asked for]. *Done 0.1.8*; a Refresh button 0.1.33.
34. **Find Duplicates in the app** [asked for]. *Done 0.1.9*; only big files (Larger than) 0.1.12.
35. **English first** [asked for]. *Done 0.1.11* (Arabic strings kept for later).
36. **One Clean Up screen** (Duplicates, Junk, Big & old) [from the critique]. *Done 0.1.13.*
37. **Progress with time left, and a health line per drive** [from the critique]. *Done 0.1.14.*
38. **Results as soon as they are found** (duplicates, junk), with Stop [asked for]. *Done 0.1.15 and 0.1.22.*
39. **Colour-blind-friendly places and kinds; a bolder search box** [asked for]. *Done 0.1.17.*
40. **⌘-click and drag-select to pick files, then trash them** [asked for]. *Done 0.1.18*; a Move N to Trash button
    0.1.28; ⌘-click kept through refreshes 0.1.31; in the grid 0.1.32.
41. **No Recent Items records** [asked for]. *Done 0.1.19.*
42. **Every date the file carries** (last opened, created, added…) [asked for]. *Done 0.1.20*, at the top 0.1.21.
43. **A Mac window** (toolbar, sidebar, inspector, Settings, Finder's right-click) [chosen from a review]. *Done 0.1.23.*
44. **Broken files, probably-unwanted files, bit-rot checks, a drive's history** [chosen: "do 3 4 6 8"]. *Done 0.1.25.*
45. **Smooth lists at 100k rows; deletes never wait behind indexing** [chosen from a critique]. *Done 0.1.34.*
46. **Less code: unused app code, engine features the window can't reach, the CLI** [asked for]. *Done 0.1.35*; the
    last small bits are under To do later.
47. **Better search: details found by plain words, why a file matched, help when nothing is found, Find Similar,
    size and length in words, Compare Places, suggestions while typing** [chosen: "do 1 2 4 5 6 9 10" of ten ideas].
    *Done 0.1.36.*
48. **Word completion: the rest of the word in grey, Tab or → fills it in** [asked for: "i especailly like word
    completing…"]. *Done 0.1.36.*
49. **Browsing and discovering: details as links, groups, what's in this folder, odd ones out, related files, looks
    like this** [chosen: "do 1 4 8 11 14 15" of twenty, after the owner asked for the list to be critiqued]. *Done
    0.1.37.* Groups replaced the timeline (grouping by month is one of its choices).
50. **Range sliders with a histogram, What These Have in Common, Similar by…** [chosen: "do range sliders, what
    these have in common, similar by", the three named the strongest of the rest]. *Done 0.1.38.* Similar by… took in
    Looks Like This (By Look) and the same-place idea (Taken at the Same Place).
51. **The review's eight fixes** [chosen: "do all of them as 0.1.39", after "review the app and critique it"]. *Done
    0.1.39.* Clean Up in three tabs (Worth a Look takes in Junk, Big & Old, Broken, Unwanted and Odd Ones), places-only
    sidebar, folded choices, a list that fits, the space to free in the side panel, names only from real details,
    links that look like links, smaller fixes, scale checks and saved-only fingerprints on drives, LibraryModel split.
52. **The second review: 3, 4, 5, 7, 10, 11** [chosen: "do 3 4 5 7 10 11", after "review the app again and critique
    it"]. *Done 0.1.40.* Each fact said once, nothing cut off, choices that fit the files, named toolbar buttons,
    smaller tiles and one-value ranges as words, screenshots checked against what was found.
53. **The third review: all twelve** [chosen: "do 1 2 3 4 ( ddmmyy 24 hours time) 5 6 7 8 9 10 11 12"]. *Done 0.1.41
    (released 14 December 2026).*
    One date style, folder pills, drives in Space, a plain tray and toolbar, What Is This? only with a suggestion,
    a free-space list that shows any look, media-only contact sheet, one Done for Clean Up, clearer empty screens.
54. **A place as a link** [asked: "if the shown media has a location, i want to see it as a link"; chosen: "do 1, but
    make it a url that opens google maps via a browser"]. *Done 0.1.42 (released 14 December 2026):* "Map ↗" beside a short place, under Where. Not chosen yet
    from the ten: offline place names, a right-click menu, pin badges, an offline map, Group by Place, a Place band,
    video locations, a setting for where locations open.

## Browsing, discovering, finding similar (twenty, after a critique)

The owner asked for twenty ideas for "better browisng,. discovering content, finding silmilar" with nothing exported
or shared ("privacy is key"), then: "review the list, critique the proposed features, if weak or redundant, replace it
with a better one". Cut from the first twenty: a full-screen viewer (Review already does it), a folder tree with counts
(the Folder choices have counts), Forgotten Files (Last Opened sort and Big & Old cover it), Surprise Me (a gimmick),
From the Same Shoot (Find Similar already searches a photo's day); On This Day was merged into the calendar.
The owner chose 1, 4, 8, 11, 14 and 15 (item 49 above, *Done 0.1.37*). Not chosen yet:

- **Back and Forward:** ⌘[ ⌘] through the searches and places visited, in memory only.
- **Side by side:** 2–4 photos or videos together at the same zoom, videos playing in step, to pick the best take.
- **Albums for music:** artist → album → tracks in track order.
- **Shows for TV:** show → season → episode, missing episodes marked.
- **Stacks:** numbered series and RAW + JPEG pairs as one tile with a count.
- ~~Range sliders with a histogram~~ — *done 0.1.38* (item 50).
- **Calendar:** a month grid shaded by how much was made each day, with On This Day.
- ~~What these have in common~~ — *done 0.1.38* (item 50).
- **New since you last looked:** a saved view's count of new files since the last visit (the date kept on the drive).
- **Contains part of this video:** trailers, clips and re-edits — the costliest: fingerprints all through each video,
  a slow first pass per drive, kept on the drive.
- ~~Similar by…~~ — *done 0.1.38* (item 50).
- ~~Taken at the same place~~ — *done*: "Same place" in the related strip (0.1.37), Find Similar ▸ Taken at the Same
  Place (0.1.38).
- **Same song, other files:** the same title and artist at nearly the same length, another format or quality.
- ~~Name family~~ — *done 0.1.38*: Find Similar ▸ By Name.

The strongest of these, for what they cost, were range sliders, what these have in common and Similar by… —
chosen next and done in 0.1.38 (By Name took in the name family too). Of the nine left, the cheapest with the most
effect: Back and Forward (in memory only, no engine change), Same Song, Other Files (title and artist are indexed
already) and the calendar (the date bars of 0.1.38, by day). Side by side and Stacks change the window more;
Contains Part of This Video is still the costliest.

## To do later

- **A chosen kind as a ticked button** (seen in 0.1.47's screenshots): choosing Images shows it only as a pill in
  the search box; the Images button leaves the row instead of staying ticked. The engine lists a chosen kind without
  a count; keep it in the row, ticked.

- **Switching views with 40,000 files selected** (found in 0.1.39's first CI run): the list redraws its selection and
  the window can stall over 2 s. The self-test now switches views with one file chosen; Select All alone is still
  checked. Look at keeping the selection out of the view switch.
- **Unused since 0.1.39:** the strings `summary.kinds`, `summary.folders`, `summary.dupes`, `summary.findDupes`,
  `tools.help`, `odd.menu`, `cleanup.junk.menu` and `refresh.help` (the old side panel bars, the toolbar's Tools menu
  and Refresh button). Remove with the bits below.

- **Last unused bits (asked for later, after the 0.1.35 clean-up).** About 27 screen texts nothing shows, in both
  `en.lproj` and `ar.lproj`: `sidebar.filters`, `filters.none`, `column.kind`, `results.count`, `details.none`,
  `details.modified`, `details.created`, `drive.state.detached`, `refine.more`, `refine.fewer`, `refine.more.help`,
  `refine.fewer.help`, `refine.leftOut.help`, `refine.leftOut.spoken`, `refine.remove`, `dupes.close`,
  `summary.hint`, `sweep.button`, `sweep.help`, `cleanup.untouched`, `drive.info.format`, `drive.info.state`,
  `drive.info.files`, `drive.info.indexOn`, `drive.info.indexMac`, `views.moveLeft`, `views.moveRight`. Also code
  only the tests call: `core.FindJunk`, `index.ReplaceRoot`, `query.All`, `media.FromFFprobe` and
  `media.HasHDR10Plus` (move into the tests), and the app's unused `Engine.retire()` (delete). No visible change.

## Faster development (2026-12-23 and 24)

The owner: "give me 10 suggestions on making this faster ?", then "do all 10", then "i want to avoid the gthub wait
and do as much as possible locally".

- ~~One Mac per commit~~ — *done*: the engine's macOS tests run in the app job.
- ~~The owner's Mac as the runner~~ — *done 2026-12-24* (`MAC_RUNNER`, greyM3): about 4 minutes a push, no queue.
- ~~A watchdog for Macs that never come~~ — *done*: restarts a run after 8 minutes of waiting.
- ~~A second Mac pool on retry~~ — *tried and dropped* (`macos-15`: no sooner, and the self-test fails there).
- ~~Swift build cache~~ — *done* (on GitHub's Macs; the owner's Mac keeps its builds in place).
- ~~Ship when green~~ — *done*: `Ship-when-green: yes` in a commit message.
- ~~Documents build nothing~~ — *was already so*.
- ~~Ship from the owner's Mac~~ — *done*: `app/scripts/ship-local.sh` (tests, marks, releases, main in about 6 min).
- ~~Sessions on the owner's Mac~~ — *done*: `claude remote-control` in `~/laserdotplus`.
- **One chip on branches** — *not done*: the release reuses the branch's universal build, and the owner's Mac makes
  the time small anyway.
- **Keep the Mac awake** (suggested, the owner's choice): `sudo pmset -c sleep 0`, so a push is never held until it
  wakes.
- ~~The owner's Mac stays private as the runner~~ — *done in 0.1.44*: the self-test sees only its test drive, checks
  the report before anything leaves the Mac, puts settings and keychains back, and no longer drops a test copy of the
  app in the Trash (AppCleaner's SmartDelete popped up at every run).
- **ffmpeg built once per recipe** — *done in 0.1.44*: rebuilt only when its version, chips or script change; the
  first universal build took about 2 minutes on greyM3, later runs reuse it.

## The redesign (0.1.47)

From the owner's mock-up ("The File Workshop"). Built: the sidebar with each drive's fullness, indexing time left and
a red bar when nearly full; Drive Health; filter drop-downs and kind buttons; the sort and view bar; Preview with a
filmstrip and double-click zoom; the action bar with keys and counts; Compare (six side by side); "2 copies" tags;
rename suggestions; related files by reason; the review tray that opens; the folding side panel; the clickable path
with Undo. Left out at the owner's word ("dont do 9 11 12"): lens, aperture, shutter and ISO (the engine does not
read them yet), a map picture (it would need the network), and the lamp drawing and "The File Workshop" title.

