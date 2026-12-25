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
need(sorted(r.get("all_names", [])) == ["beach trip.jpg", "invoice march.pdf"], "both files listed")
need(r.get("search_invoice") == ["invoice march.pdf"], "typing 'invoice' finds the invoice")
need(r.get("images") == ["beach trip.jpg"], "the Pictures kind keeps only the picture")
need((r.get("list_width") or 0) >= 300, "the file list has room (%s points wide)" % r.get("list_width"))
need(r.get("outside") == 0, "nothing outside the test folder was shown")
need(r.get("drives") == 0, "no real drive is seen")
need(r.get("shot_all") is True and r.get("shot_images") is True, "screenshots taken")
texts = r.get("texts", [])
need("Images" in texts, "the Pictures kind button is named (Images)")
need(not any(t.count(".") == 1 and t.split(".")[0] in ("Dates", "General", "Image", "Photo") for t in texts), "detail labels are words, not keys")
need(texts.count("Dates") <= 1, "the dates are shown once")
need("beach trip.jpg" in texts, "the chosen file's name in the details")
for b in bad:
    print("FAIL:", b)
print("self-test:", "FAILED" if bad else "passed")
sys.exit(1 if bad else 0)
