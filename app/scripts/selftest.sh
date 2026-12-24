#!/usr/bin/env bash
# The self-test of the real app (index, search, filters, grid, details, trash
# and undo, a drive), on CI's Mac or the owner's: the same script for both.
# Needs app/build/Laserdot+.app (bundle.sh). Prints the report and the
# screenshots (base64, "=== SCREENSHOT name.png"), then judges the report.
#
#   app/scripts/selftest.sh              # SELFTEST_KEEP=dir also keeps report + screenshots there
#
# On the owner's Mac it uses its own index (a temporary LASERDOT_DB), a
# temporary disk image as the drive, and puts the app's settings back
# afterwards. The window takes the screen for about five minutes; leave the
# keyboard alone while it types. On the owner's Mac as the CI runner (MAC_RUNNER,
# since 2026-12-24) it runs this way for every push.
set -euo pipefail
cd "$(dirname "$0")/../.."
APP="app/build/Laserdot+.app"
test -x "$APP/Contents/MacOS/LaserdotPlus" || { echo "build the app first (bundle.sh)" >&2; exit 1; }

# Checked before anything is set up (and before the clean-up below could
# eject it): a drive called LDPlus that is not this test's is left alone.
[ -d /Volumes/LDPlus ] && { echo "/Volumes/LDPlus is in use: eject it first" >&2; exit 1; }
# SELFTEST_KEEP: replaced only if it is an earlier self-test's output (or
# empty), and emptied now, so nothing from an earlier run is left in it
# whatever happens to this one.
if [ -n "${SELFTEST_KEEP:-}" ]; then
  if [ -d "$SELFTEST_KEEP" ] && [ -n "$(ls -A "$SELFTEST_KEEP")" ] && [ ! -f "$SELFTEST_KEEP/report.json" ]; then
    echo "SELFTEST_KEEP=$SELFTEST_KEEP holds other files: not replaced" >&2; exit 1
  fi
  rm -rf "$SELFTEST_KEEP"
fi

work=$(mktemp -d)
prefs="$work/prefs.plist"
# The app's settings, saved to be put back. When there are some and they
# can't be saved, the test does not run (it would lose them).
had_prefs=false
if defaults read app.laserdot.LaserdotPlus >/dev/null 2>&1; then
  defaults export app.laserdot.LaserdotPlus "$prefs" && [ -s "$prefs" ] || { echo "could not save the app's settings: not run" >&2; rm -rf "$work"; exit 1; }
  had_prefs=true
fi
attached=false
cleanup() {
  # Only the disk image this test attached.
  if $attached; then hdiutil detach /Volumes/LDPlus -force >/dev/null 2>&1 || true; fi
  # Always, CI included: CI runs on the owner's Mac too (MAC_RUNNER).
  if $had_prefs; then
    defaults import app.laserdot.LaserdotPlus "$prefs" || echo "::error::the app's settings could not be put back: they are in $prefs" >&2
  else
    defaults delete app.laserdot.LaserdotPlus >/dev/null 2>&1 || true
  fi
  # Only this test's engine (started with --db in $work), never the owner's own Laserdot+.
  pkill -f -- "--db $work/data/index.db" 2>/dev/null || true
  # The settings stay on the disk if they could not be put back.
  if $had_prefs && [ "$(defaults read app.laserdot.LaserdotPlus >/dev/null 2>&1 && echo y)" != y ]; then
    rm -rf "$work/fixtures" "$work/drive.sparseimage" "$work/selftest" "$work/data"
  else
    rm -rf "$work"
  fi
}
trap cleanup EXIT

fx="$work/fixtures"
mkdir -p "$fx/Trips/2023" "$fx/Trips/2024" "$fx/Photos" "$fx/Films" "$fx/Docs"
for i in 1 2 3 4 5; do sips -z $((200 + i * 40)) $((300 + i * 40)) app/Resources/AppIcon.png --out "$fx/Photos/IMG_000$i.png" >/dev/null; done
sips -s format jpeg -z 256 256 app/Resources/AppIcon.png --out "$fx/Photos/beach trip.jpg" >/dev/null
# Taken somewhere: its Location row links to Google Maps (0.1.42).
python3 app/scripts/add-gps.py "$fx/Photos/beach trip.jpg" 29.3759 47.9774
cp internal/media/testdata/dupes/clip.mp4 "$fx/Films/VID_2034.mp4"
# A video among the photos: Clean Up ▸ Odd Ones Out finds it.
cp internal/media/testdata/av1.mp4 "$fx/Photos/MOV_0001.mp4"
cp internal/media/testdata/pal.mkv "$fx/Films/reel.mkv"
echo rome > "$fx/Trips/2023/rome trip.txt"
echo paris > "$fx/Trips/2024/paris trip.txt"
printf 'region,amount\nnorth,1\nsouth,2\n' > "$fx/Docs/sales.csv"
echo trash me > "$fx/trashme.txt"
# Junk for Clean Up ▸ Junk: a system file, a download left unfinished two
# days ago, an empty folder.
echo x > "$fx/Photos/.DS_Store"
echo partial > "$fx/Docs/film.mkv.part" && touch -t "$(date -v-2d +%Y%m%d%H%M)" "$fx/Docs/film.mkv.part"
mkdir -p "$fx/Old/Empty"
# A drive plugged in: indexed by itself, its index on the drive. exFAT, like
# most portable drives (the owner's T5 EVO): no reliable file events, ._
# files, no inodes to trust.
hdiutil create -type SPARSE -size 1g -fs ExFAT -volname LDPlus "$work/drive" >/dev/null
for i in 1 2 3 4 5; do
  if hdiutil attach "$work/drive.sparseimage" >/dev/null; then attached=true; break; fi
  sleep $((i * 3))
done
$attached && [ -d /Volumes/LDPlus ] || { echo "::error::the test drive could not be attached"; exit 1; }
mkdir -p /Volumes/LDPlus/Movies && cp internal/media/testdata/vp9.webm /Volumes/LDPlus/Movies/holiday.webm
cp internal/media/testdata/vp9.webm /Volumes/LDPlus/Movies/spare.webm   # deleted behind the app's back

out="$work/selftest"
export LASERDOT_DB="$work/data/index.db"
# Only the test drive: the drives plugged into this Mac (the owner's, when it
# is the CI runner) are never listed, indexed, shown or screenshotted.
export LASERDOT_ONLY_VOLUMES=/Volumes/LDPlus
LASERDOT_SELFTEST="$out" LASERDOT_SELFTEST_FOLDER="$fx" "$APP/Contents/MacOS/LaserdotPlus" > "$work/app.log" 2>&1 &
app=$!
# A run that hangs is sampled (where every thread is stuck), then stopped.
for i in $(seq 1 400); do kill -0 "$app" 2>/dev/null || break; sleep 1; done
if kill -0 "$app" 2>/dev/null; then
  echo "::error::Laserdot+ hung — where its threads are:"
  sample "$app" 3 2>/dev/null | head -400 || true
  echo "--- engine:"; pgrep -fl laserdotd || true
  kill -9 "$app" || true
  echo "--- app.log:"; cat "$work/app.log"
  exit 1
fi
echo "--- the drive's own folder (its index lives there):"; ls -la /Volumes/LDPlus/.laserdot || true
test -f "$out/report.json" || { echo "no report"; exit 1; }
# Before the report or any screenshot leaves this Mac (the job log and artifacts of a public
# repository): the app saw no drive but the test's own.
# Fails closed: a report without both lists (or not lists of names) passes
# nothing on.
python3 - "$out/report.json" <<'PY' || { echo "::error::the self-test's drive check failed (another drive seen, or the report lacks its drive lists): no report or screenshots kept"; exit 1; }
import json, sys
r = json.load(open(sys.argv[1]))
seen = set()
for key in ("drives", "space_drives"):
    v = r.get(key)
    if not isinstance(v, list) or not all(isinstance(x, str) for x in v):
        sys.exit(1)
    seen |= set(v)
sys.exit(0 if seen <= {"LDPlus"} and "LDPlus" in seen else 1)
PY
cat "$out/report.json" || { cat "$work/app.log"; exit 1; }
if [ -n "${CI:-}" ]; then
  for f in "$out"/*.png; do echo "=== SCREENSHOT $(basename "$f")"; base64 -i "$f" | tr -d '\n'; echo; done
fi
if [ -n "${SELFTEST_KEEP:-}" ]; then
  # Emptied at the start; filled only now, after the drive check.
  mkdir -p "$SELFTEST_KEEP" && cp -R "$out"/* "$SELFTEST_KEEP"/
fi
python3 app/scripts/check-selftest.py "$out/report.json" /Volumes/LDPlus "$(dirname "$LASERDOT_DB")"
