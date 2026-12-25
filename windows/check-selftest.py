"""Judges the Windows self-test's report (windows/LaserdotPlus/SelfTest.cs)."""
import json
import sys

r = json.load(open(sys.argv[1], encoding="utf-8"))
bad = []
def need(ok, what):
    if not ok:
        bad.append(what)

need(r.get("ok") is True, "the self-test finished (" + str(r.get("error")) + ")")
need(r.get("network_denied") is True, "the engine runs without the network")
need(r.get("protocol") == 5, "protocol 5")
need(r.get("all_names") == ["beach trip.jpg", "holiday.mp4", "invoice march.pdf", "song.mp3"], "every file listed: %s" % r.get("all_names"))
need((r.get("list_width") or 0) >= 300, "the file list has room (%s points wide)" % r.get("list_width"))
need(len(r.get("menus") or []) >= 1, "the choice drop-downs show (%s)" % r.get("menus"))
need((r.get("suggestions") or 0) >= 1, "typing suggests (%s)" % r.get("suggestions"))
need(r.get("search_invoice") == ["invoice march.pdf"], "typing 'invoice' finds the invoice")
need((r.get("relax_links") or 0) >= 1, "nothing found offers what to leave out (%s)" % r.get("relax_links"))
need(r.get("images") == ["beach trip.jpg"], "the Images kind keeps only the picture")
need((r.get("grid_pictures") or 0) >= 1, "the grid shows pictures (%s)" % r.get("grid_pictures"))
texts = r.get("texts", [])
need("Images" in texts, "the Images kind button is named")
need(not any(t.count(".") == 1 and t.split(".")[0] in ("Dates", "General", "Image", "Photo", "Video") for t in texts), "detail labels are words, not keys")
need(texts.count("Dates") <= 1, "the dates are shown once")
need("holiday.mp4" in texts, "the chosen file's name in the details")
need((r.get("detail_links") or 0) >= 1, "a detail value links to the files that share it (%s)" % r.get("detail_links"))
need(r.get("selected_all") == 4, "Select All chose every file (%s)" % r.get("selected_all"))
# Windows' own video reader (MediaClip) refuses every video on some Windows
# builds (Insider 26300, December 2026): that is Windows, not Laserdot+ — the
# tile keeps its video icon. Said loudly, not failed; anything else fails.
errs = r.get("picture_error") or ""
if (r.get("frames") or 0) == 0 and "video clip:" in errs and "video thumbnail" not in errs:
    print("WARNING: this Windows build's video reader refuses videos (%s): no frames, icons shown" % r.get("windows"))
else:
    need((r.get("frames") or 0) >= 1, "a video shows its frames (%s; %s)" % (r.get("frames"), errs))
need(r.get("similar_menu") is True, "Find Similar is offered for a file")
need(r.get("map") is True, "a photo with a place shows Map")
need((r.get("common") if r.get("common") is not None else -1) >= 0, "several files chosen show what they share (%s)" % r.get("common"))
need(r.get("folder") is True, "a folder shows what it holds")
need((r.get("dupe_groups") or 0) >= 1, "Clean Up finds the copied picture (%s groups)" % r.get("dupe_groups"))
need(r.get("dupes_moved") == 1 and r.get("dupes_left") == 1, "one copy went to the Recycle Bin, one stayed (%s moved, %s left)" % (r.get("dupes_moved"), r.get("dupes_left")))
need(r.get("undo_restored") is True, "Ctrl+Z puts the copy back from the Recycle Bin")
need((r.get("junk") or 0) >= 1, "Clean Up finds the junk (%s)" % r.get("junk"))
for t in ("bigOld", "odd", "unclear"):
    need((r.get("listed_" + t) if r.get("listed_" + t) is not None else -1) >= 0, "the %s tab answers" % t)
need(r.get("outside") == 0, "nothing outside the test folder was shown")
need(r.get("drives") == 0, "no real drive is seen")
need(r.get("updates_menu") is True, "Tools offers Check for Updates (the update helper is bundled)")
need(r.get("version", "0") != "0" and not str(r.get("version")).startswith("1.0.0"), "the app knows its version")
for s in ("list", "nothing", "grid", "details", "photo", "common", "folder", "cleanup", "junk"):
    need(r.get("shot_" + s) is True, "screenshot " + s)
for b in bad:
    print("FAIL:", b)
print("self-test:", "FAILED" if bad else "passed")
sys.exit(1 if bad else 0)
