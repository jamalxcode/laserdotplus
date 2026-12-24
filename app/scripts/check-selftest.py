#!/usr/bin/env python3
"""Judges the self-test of the real Laserdot+ app (report.json).

usage: check-selftest.py REPORT.json DRIVE_MOUNT MAC_DATA_DIR
"""
import json
import re
import os
import sys

report_path, drive, mac_data = sys.argv[1], sys.argv[2], sys.argv[3]
r = json.load(open(report_path))
failures = []


def check(ok, what):
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        failures.append(what)


check(r.get("error") == "", f"the self-test ran to the end (error {r.get('error')!r})")
check(r.get("network_denied") is True, "the engine runs with the network denied by macOS")
check(r.get("all_count", 0) >= 8, f"every file shows with nothing typed (got {r.get('all_count')})")
check("kind" in r.get("groups", []), f"the filter sidebar offers kinds (got {r.get('groups')})")
check(r.get("typed") == ["Trips", "beach trip.jpg", "paris trip.txt", "rome trip.txt"], f"typing narrows by name, folders included (got {r.get('typed')})")
check(r.get("filtered_kinds") == ["image"], f"ticking Pictures shows only pictures (got {r.get('filtered_kinds')})")
check(any("image" in t for t in r.get("kind_ticked", [])), f"the chosen kind stays as a ticked button (got {r.get('kind_ticked')})")
check("kind:image" in r.get("filtered_query", ""), f"the tick becomes a filter (got {r.get('filtered_query')!r})")
check({"dates.created", "dates.modified"} <= set(r.get("dates_keys", [])), f"the file's created and modified dates are read (got {r.get('dates_keys')})")
check(r.get("details_sections", [None])[0] == "dates", f"the details panel starts with the file's dates (got {r.get('details_sections')})")
check("video" in r.get("details_sections", []) and "general" in r.get("details_sections", []),
      f"the details panel describes the video (got {r.get('details_sections')})")
check(r.get("trashed") is True and r.get("trash_hidden") is True, "Move to Trash moves the file and drops it from the list")
check(r.get("restored") is True, "Undo puts it back")
check(r.get("clicks") == [True, True, True], f"a click selects one, ⌘-click adds one and takes it out again (got {r.get('clicks')})")
check(r.get("highlighted", 0) >= 3, f"the letters typed are marked in the names found (got {r.get('highlighted')})")
check("kind:video" in r.get("suggestions", []), f"typing kind:vi suggests kind:video (got {r.get('suggestions')})")
check(r.get("completion") == "deo", f"the rest of the suggested word shows in grey (got {r.get('completion')!r})")
check(r.get("arrow_mid_word") is False, "→ with the caret inside the word moves the caret, as usual")
check(r.get("picked") == "kind:video ", f"Tab fills in the suggestion (got {r.get('picked')!r})")
check("kind:video" in r.get("ways", []), f"nothing found: it offers to leave out kind:video (got {r.get('ways')})")
check(r.get("relaxed_text") == "trip", f"taking that way leaves the word typed (got {r.get('relaxed_text')!r})")
check(r.get("similar", "").startswith(("kind:video duration:", "ext:mp4")), f"Find Similar searches for files like it (got {r.get('similar')!r})")
check(r.get("compare_only_a", 0) >= 2 and "holiday.webm" in r.get("compare_only_b", []),
      f"Compare Places: this Mac's videos and the drive's own (got {r.get('compare_only_a')}, {r.get('compare_only_b')})")
check(r.get("view_on_drive") is True, "a drive's saved view is kept on the drive, not on this Mac")
check(r.get("tray_summary", "").startswith("1 file for the Trash · ") and "0 to" not in r.get("tray_summary", "")
      and r.get("tray_button") == "Move to Trash…", f"the tray says what it holds and does (got {r.get('tray_summary')!r}, {r.get('tray_button')!r})")
check(r.get("place_screen") is True, "the place screenshot shows the list, not What Is This? or review")
check(r.get("space_items", 0) > 0, f"Clean Up ▸ Space lists the folders by size (got {r.get('space_items')})")
if r.get("space_everywhere") and "LDPlus" in r.get("drives", []):
    check("LDPlus" in r.get("space_drives", []), f"Space lists the plugged-in drive with this Mac's folders (got {r.get('space_drives')})")
check(r.get("scale_indexed") is True and r.get("scale_files", 0) >= 40000, f"40,000 files are indexed (got {r.get('scale_files')})")
check(r.get("scale_junk", 0) >= 20000, f"Junk lists tens of thousands of finds (got {r.get('scale_junk')})")
check(r.get("scale_selected", 0) >= 40000, f"Select All selects all 40,000 (got {r.get('scale_selected')})")
check(r.get("scale_ranges") is True and r.get("scale_ranges_s", 99) < 10, f"range bars at 40,000 files in under 10 s (got {r.get('scale_ranges')}, {r.get('scale_ranges_s')} s)")
check(r.get("scale_groups", 0) >= 1 and r.get("scale_groups_s", 99) < 10, f"groups at 40,000 files in under 10 s (got {r.get('scale_groups')}, {r.get('scale_groups_s')} s)")
check(r.get("scale_related", 0) >= 1 and r.get("scale_related_s", 99) < 10, f"related files at 40,000 files in under 10 s (got {r.get('scale_related')}, {r.get('scale_related_s')} s)")
check(r.get("scale_longest_stall", 99) < 2.0, f"the window never stalls for 2 s at 40,000 files (longest {r.get('scale_longest_stall')} s in {r.get('scale_stall_step')!r})")
check(r.get("scale_memory_mb", 9999) < 1536, f"memory stays under 1.5 GB (got {r.get('scale_memory_mb')} MB)")
check(r.get("broken_ran") is True, "Clean Up ▸ Broken looks through the index")
check(r.get("checksums_saved", 0) > 0 and r.get("checksums_damage") == 0 and r.get("checksums_on_drive") is True,
      f"the drive's fingerprints are saved on it and checked without damage (got {r.get('checksums_saved')}, {r.get('checksums_damage')})")
check(r.get("inspector_shown") is True, "the inspector stays on (Review and Clean Up hide it only while they show)")
check(r.get("window_click") is True, "a click delivered by the window reaches the file under it")
check(r.get("window_cmd_click") == 2, f"a ⌘-click delivered by the window adds a file, and the pointer moving on keeps both (got {r.get('window_cmd_click')}, trace {r.get('selection_trace')})")
check(r.get("arrow_moves") is True, "→ moves the selection to the next file")
check(r.get("keep_oldest") is True, "Keep ▸ The Oldest Copy keeps one copy per group, the oldest")
check(r.get("double_click_opens_first") is True, "a double click opens the file its first click was on")
check(r.get("drag_box", 0) >= 2, f"dragging the mouse from empty space selects the tiles it crosses (got {r.get('drag_box')})")
check(r.get("marquee_count", 0) >= 2, f"the selection box over the grid's tiles selects what it touches (got {r.get('marquee_count')})")
check(r.get("choices_arranged") is True, "all the choices: what can be chosen comes first in each group")
check(r.get("dupes_groups", 0) >= 1, f"Find Duplicates finds the same picture at several sizes (got {r.get('dupes_groups')} groups, problem {r.get('dupes_problem')!r})")
check("private" not in r.get("friendly_path", "private") and r.get("friendly_path", "").endswith("rome trip.txt"), f"paths read like Finder's (got {r.get('friendly_path')!r})")
check(r.get("drive_delete") is True, f"a file deleted on the exFAT drive outside Laserdot+ leaves the list (listed {r.get('drive_listed')})")
names = r.get("sweep_names", [])
check("VID_2034.mp4" in names and "IMG_0001.png" in names and not any("trip" in n for n in names), f"What Is This? goes through the unclear names only (got {names})")
check(r.get("kind_colors") == 6, f"each kind has a colour of its own (got {r.get('kind_colors')})")
check(r.get("type_kinds") == ["video", "image", "document", "document", "audio", "archive"],
      f"file types take their kind's colour (got {r.get('type_kinds')})")
check(r.get("sweep_details_read") is True, "What Is This? reads the first file's details")
check(r.get("sweep_suggestion") == "", f"no name is made up from the date a file changed (got {r.get('sweep_suggestion')!r})")
check(set(r.get("junk_whys", [])) >= {"system", "partial", "empty_folder"}, f"Clean Up ▸ Junk finds system files, unfinished downloads and empty folders (got {r.get('junk_whys')})")
check(r.get("place_pill") == "This Mac", f"the chosen place is a pill in the search box (got {r.get('place_pill')!r})")
check(r.get("this_mac_count", 0) >= 1, f"This Mac shows this Mac's files (got {r.get('this_mac_count')})")
check("LDPlus" in r.get("drives", []), f"the plugged-in drive is listed (got {r.get('drives')})")
check(set(r.get("drives", [])) <= {"LDPlus"}, f"no drive but the test's own is seen (got {r.get('drives')})")
check(r.get("crumbs") == ["LDPlus=/Volumes/LDPlus", "Movies=/Volumes/LDPlus/Movies"], f"the path's folders are each a place to click (got {r.get('crumbs')})")
check(str(r.get("used_text", "")).endswith("(99%)"), f"a disk says how much of it is used (got {r.get('used_text')!r})")
check(r.get("full_bar") == [True, False], f"a nearly full disk shows red (got {r.get('full_bar')})")
check(bool(r.get("health_fs")), f"Drive Health reads this Mac's disk (got {r.get('health_fs')!r})")
check(r.get("preview_mode") == "preview", f"the Preview view opens (got {r.get('preview_mode')!r})")
check(r.get("ease_words") == [], f"every view has a name and every new hint is written (missing {r.get('ease_words')})")
check(r.get("cleanup_forgotten") is True, "choosing another place forgets the last place's clean-up lists")
check(r.get("tray_count") == 1 and r.get("review_index") == 2, f"review mode: T marks one for the tray, K keeps (got {r.get('tray_count')}, {r.get('review_index')})")
check(r.get("external_listed") is True and r.get("external_delete") is True,
      "a file deleted outside Laserdot+ (as in Finder) leaves the list by itself")
check(r.get("select_all") is True, "Select All selects every file of the place")
check({"video", "image"} <= set(r.get("group_labels", [])), f"Groups puts the files under their kinds (got {r.get('group_labels')})")
check(r.get("link_finds_file") is True, f"a detail clicked in the side panel finds files like it (link {r.get('detail_link')!r})")
check(r.get("folder_text") == "kind:folder" and r.get("folder_pill", "").startswith("In "),
      f"a folder followed is a pill, not its path in the search box (got {r.get('folder_text')!r}, {r.get('folder_pill')!r})")
check(r.get("map_location") == "29.376, 47.977" and r.get("map_url") == "https://www.google.com/maps?q=29.37590,47.97740",
      f"a picture's place is short and links to Google Maps (got {r.get('map_location')!r}, {r.get('map_url')!r})")
check(r.get("summary_files", 0) >= 7 and {"image", "video"} <= set(r.get("summary_kinds", [])),
      f"a folder selected is summed up (got {r.get('summary_files')} files, kinds {r.get('summary_kinds')})")
check(any(x.endswith(" looks") for x in r.get("related", [])), f"related files: the pictures beside it that look alike (got {r.get('related')})")
looks = r.get("looks", [])
check("IMG_0002.png" in looks and "IMG_0001.png" not in looks and "MOV_0001.mp4" not in looks,
      f"Looks Like This finds the same picture at other sizes (got {looks}, compared {r.get('looks_checked')})")
for s in ("list", "dark", "highlight"):
    check(r.get(f"rows_{s}") == r.get(f"results_{s}") and (r.get(f"rows_{s}") or 0) > 0,
          f"the {s} screenshot shows the files found ({r.get(f'rows_{s}')} rows drawn, {r.get(f'results_{s}')} found)")
check(re.fullmatch(r"1[45]/11/23 \d\d:\d\d", r.get("date_text", "")) is not None
      and re.fullmatch(r"Today \d\d:\d\d", r.get("date_today", "")) is not None,
      f"dates read dd/MM/yy HH:mm, and Today HH:mm (got {r.get('date_text')!r}, {r.get('date_today')!r})")

check(r.get("range_flat_text") == "Length: none", f"a measure with nothing to chart is a line of words (got {r.get('range_flat_text')!r})")
check(r.get("cleanup_tabs") == ["duplicates", "space", "worth"], f"Clean Up has three tabs (got {r.get('cleanup_tabs')})")
wf = r.get("worth_found", {})
check(r.get("worth_all_done") is True and set(wf) == {"junk", "bigOld", "broken", "unwanted", "odd"} and all(v >= 0 for v in wf.values()),
      f"Look at All looks for every Worth a Look reason (got {wf})")
check(wf.get("junk", 0) >= 1 and wf.get("odd", 0) >= 1, f"Worth a Look finds the fixtures' junk and odd ones (got {wf})")
check(r.get("worth_looked_here") is True, "the side panel's space to free is for this place")
check("MOV_0001.mp4 kind" in r.get("odd", []), f"Odd Ones Out finds the video among the photos (got {r.get('odd')})")
check(set(r.get("range_fields", [])) >= {"fsize", "modified", "duration", "height"}, f"the range sliders show size, date, length and height (got {r.get('range_fields')})")
check(r.get("range_token", "").startswith("fsize:") and r.get("range_found", 0) >= r.get("range_bar", 1) > 0,
      f"a bar chosen keeps its files (got {r.get('range_token')!r}: {r.get('range_found')} found, {r.get('range_bar')} in the bar)")
check({"kind", "ext", "folder"} <= set(r.get("common_fields", [])) and r.get("common_count", 0) >= 3,
      f"What These Have in Common: three pictures share kind, type and folder (got {r.get('common_fields')}, finds {r.get('common_count')})")
check(r.get("common_applied") is True, "Show Files finds the files that share it")
check(r.get("similar_name") == "img", f"Find Similar ▸ By Name finds the IMG_ family (got {r.get('similar_name')!r})")
check("rome trip.txt" in r.get("similar_cannot", ""), f"a file that can't be compared that way says why (got {r.get('similar_cannot')!r})")
for s in ("list", "filtered", "grid", "sheet", "groups", "link", "folder", "related", "looks", "odd", "map", "ranges", "common", "details", "review", "tray", "place", "marquee", "duplicates", "sweep", "dark", "junk", "worth", "space", "preview", "highlight", "suggest", "relax", "compare"):
    check(s in r.get("screenshots", []), f"screenshot {s} taken")

# Privacy, checked on the real Mac: the drive's index is on the drive, and
# nothing in this Mac's data folder names the drive's file.
check(os.path.isdir(os.path.join(drive, ".laserdot")), "the drive's index is on the drive (.laserdot)")
leaks = []
for root, _, files in os.walk(mac_data):
    for f in files:
        p = os.path.join(root, f)
        try:
            data = open(p, "rb").read()
        except OSError:
            continue
        if b"holiday.webm" in data or b"holiday" in data and b"LDPlus" in data:
            leaks.append(os.path.relpath(p, mac_data))
check(not leaks, f"nothing on this Mac names the drive's files (found in {leaks})")

if failures:
    print(f"\n{len(failures)} check(s) failed")
    sys.exit(1)
print("\nall checks passed")
