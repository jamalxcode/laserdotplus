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

work=$(mktemp -d)
prefs="$work/prefs.plist"
defaults export app.laserdot.LaserdotPlus "$prefs" 2>/dev/null || rm -f "$prefs"
cleanup() {
  hdiutil detach /Volumes/LDPlus -force >/dev/null 2>&1 || true
  if [ -z "${CI:-}" ]; then
    if [ -f "$prefs" ]; then defaults import app.laserdot.LaserdotPlus "$prefs"; else defaults delete app.laserdot.LaserdotPlus >/dev/null 2>&1 || true; fi
  fi
  # Only this test's engine (started with --db in $work), never the owner's own Laserdot+.
  pkill -f -- "--db $work/data/index.db" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
[ -d /Volumes/LDPlus ] && { echo "/Volumes/LDPlus is in use: eject it first" >&2; exit 1; }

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
for i in 1 2 3 4 5; do hdiutil attach "$work/drive.sparseimage" >/dev/null && break; sleep $((i * 3)); done
mkdir -p /Volumes/LDPlus/Movies && cp internal/media/testdata/vp9.webm /Volumes/LDPlus/Movies/holiday.webm
cp internal/media/testdata/vp9.webm /Volumes/LDPlus/Movies/spare.webm   # deleted behind the app's back

out="$work/selftest"
export LASERDOT_DB="$work/data/index.db"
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
cat "$out/report.json" || { cat "$work/app.log"; exit 1; }
if [ -n "${CI:-}" ]; then
  for f in "$out"/*.png; do echo "=== SCREENSHOT $(basename "$f")"; base64 -i "$f" | tr -d '\n'; echo; done
fi
if [ -n "${SELFTEST_KEEP:-}" ]; then rm -rf "$SELFTEST_KEEP" && mkdir -p "$SELFTEST_KEEP" && cp -R "$out"/* "$SELFTEST_KEEP"/; fi
python3 app/scripts/check-selftest.py "$out/report.json" /Volumes/LDPlus "$(dirname "$LASERDOT_DB")"
