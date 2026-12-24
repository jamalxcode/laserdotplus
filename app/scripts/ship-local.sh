#!/usr/bin/env bash
# Ships Laserdot+ from the owner's Mac, without waiting for GitHub's Macs:
# runs every check CI runs (Go, Swift, the bundle, the updater, the self-test of
# the real app), then marks the commit tested on GitHub (status "local-mac",
# so CI there does not test it again), fast-forwards main to it and publishes
# CHANGELOG.md's newest version if it has no release yet.
#
#   app/scripts/ship-local.sh               # test, main, release
#   app/scripts/ship-local.sh --no-release  # test, main
#   app/scripts/ship-local.sh --no-main     # test and mark only (the branch is pushed, main is not touched)
#   app/scripts/ship-local.sh --skip-tests  # build + self-test only (Go and Swift tests already passed here)
#
# Run it on a branch (or main) with everything committed; main must already be
# part of it. Needs Xcode (the full app: Swift tests), Go, Python 3 and the
# GitHub CLI signed in (`gh auth login`). The first run also builds ffmpeg
# (about 10 minutes). The self-test takes the screen for about five minutes.
set -euo pipefail
cd "$(dirname "$0")/../.."

release=true main=true tests=true
for a in "$@"; do
  case "$a" in
    --no-release) release=false ;;
    --no-main) main=false; release=false ;;
    --skip-tests) tests=false ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

for tool in go swift gh git hdiutil python3; do
  command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done
gh auth status >/dev/null 2>&1 || { echo "sign in first: gh auth login" >&2; exit 1; }
if $tests && xcode-select -p 2>/dev/null | grep -q CommandLineTools; then
  echo "the Swift tests need the full Xcode app (xcode-select -s /Applications/Xcode.app)" >&2; exit 1
fi
[ -z "$(git status --porcelain)" ] || { echo "commit or stash your changes first" >&2; exit 1; }

repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
branch=$(git rev-parse --abbrev-ref HEAD)
sha=$(git rev-parse HEAD)
git fetch --quiet origin main
git merge-base --is-ancestor origin/main "$sha" || { echo "main has commits this branch lacks: rebase on origin/main first" >&2; exit 1; }
v=$(awk '/^## [0-9]+\.[0-9]+\.[0-9]+/ {print $2; exit}' CHANGELOG.md)
[ -n "$v" ] || { echo "no ## x.y.z section in CHANGELOG.md" >&2; exit 1; }
if $release && gh release view "v$v" -R "$repo" >/dev/null 2>&1; then
  echo "== v$v is already released: main only (add a new ## section to CHANGELOG.md to release)"
  release=false
fi
echo "== Laserdot+ $v, ${sha:0:7} on $branch"
start=$(date +%s)
step() { echo; echo "== $1 ($(( ($(date +%s) - start) / 60 )) min)"; }

step "Go: gofmt, vet"
test -z "$(gofmt -l .)" || { gofmt -l .; exit 1; }
go vet ./...
if $tests; then
  step "Go tests (race detector, as on CI's Linux and Mac)"
  go test -race ./...
  step "Engine at a drive's scale (300,000 files)"
  LASERDOT_SCALE=300000 go test ./internal/core -run TestDriveScale -count=1 -timeout 15m
fi

step "Privacy checks"
if grep -rnE 'URLSession|NWConnection|CFNetwork|CFSocket|import Network|WKWebView' app/Sources --include='*.swift' | grep -v '^app/Sources/UpdateCheck/'; then
  echo "network code outside app/Sources/UpdateCheck" >&2; exit 1
fi
if grep -noE 'https?://[A-Za-z0-9.-]+' app/Sources/UpdateCheck/*.swift | grep -v 'https://github.com'; then
  echo "the update check names a host other than github.com" >&2; exit 1
fi
if grep -rn 'QLThumbnailGenerator' app/Sources --include='*.swift'; then
  echo "QLThumbnailGenerator writes thumbnails to a system cache" >&2; exit 1
fi

step "Build (universal)"
VERSION="$v" app/scripts/build-go.sh universal
app/scripts/build-ffmpeg.sh   # for the chips laserdotd was built for
(cd app && swift build)
if $tests; then
  step "Swift tests"
  (cd app && LASERDOTD="$PWD/build/go/laserdotd" swift test)
fi
VERSION="$v" BUILD="local-$(date +%Y%m%d%H%M)" app/scripts/bundle.sh
APP="app/build/Laserdot+.app"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
for t in ffprobe ffmpeg; do
  protos=$("$APP/Contents/MacOS/$t" -hide_banner -protocols | tr -d ' ' | grep -vE '^(Supportedfileprotocols:|Input:|Output:)$' | sort -u | tr '\n' ' ')
  [ "$protos" = "file pipe " ] || { echo "$t supports more than file and pipe: $protos" >&2; exit 1; }
done
out=$(mktemp -d)
app/scripts/make-dmg.sh "$out/LaserdotPlus-$v.dmg"

step "The updater: latest version, and swapping it in for an older copy"
latest=$("$APP/Contents/MacOS/laserdotplus-update-check")
echo "$latest" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "unexpected answer: $latest" >&2; exit 1; }
d=$(mktemp -d)
ditto "$APP" "$d/Laserdot+.app"
sleep 3 & pid=$!
LASERDOTPLUS_UPDATE_NO_OPEN=1 "$APP/Contents/MacOS/laserdotplus-update-check" --install "$latest" --app "$d/Laserdot+.app" --pid "$pid" | tee "$d/out.txt"
grep -qx ready "$d/out.txt"
got=$(defaults read "$d/Laserdot+.app/Contents/Info" CFBundleShortVersionString)
[ "$got" = "$latest" ] || { echo "the updater installed $got, expected $latest" >&2; exit 1; }
rm -rf "$d"

step "Self-test of the real app (hands off the keyboard for about five minutes)"
app/scripts/selftest.sh

step "Marking ${sha:0:7} tested on this Mac"
# GitHub needs the commit before it takes a status: pushed under a name CI ignores.
git push --quiet origin "$sha:refs/heads/local-tested/$sha"
gh api -X POST "repos/$repo/statuses/$sha" -f state=success -f context=local-mac \
  -f description="every CI check passed on the owner's Mac (ship-local.sh)" >/dev/null
[ "$branch" != main ] && [ "$branch" != HEAD ] && git push --quiet origin "$sha:refs/heads/$branch" --force-with-lease="$branch"

if $main; then
  git fetch --quiet origin main
  git merge-base --is-ancestor origin/main "$sha" || { echo "main moved while testing: rebase on origin/main and run again" >&2; exit 1; }
  if $release; then
    step "Release $v"
    # Before main moves, so release.yml (after main's CI) finds it published.
    { awk -v h="## $v" '$0 == h {on=1; next} /^## / {on=0} on' CHANGELOG.md; echo
      echo "Open the disk image and drag Laserdot+ to Applications. The first time, right-click Laserdot+ → Open (the app is not notarized). From 0.1.5 on, Laserdot+ updates itself: Install and Relaunch when it says a newer version is out."; } >"$out/notes.md"
    # Also under a fixed name: the README links to releases/latest/download/LaserdotPlus.dmg.
    cp "$out/LaserdotPlus-$v.dmg" "$out/LaserdotPlus.dmg"
    gh release create "v$v" "$out/LaserdotPlus-$v.dmg" "$out/LaserdotPlus.dmg" -R "$repo" \
      --target "$sha" --title "Laserdot+ $v" --notes-file "$out/notes.md"
  fi
  step "main → ${sha:0:7}"
  git push origin "$sha:refs/heads/main"
fi
git push --quiet origin ":refs/heads/local-tested/$sha" || true
rm -rf "$out"
echo; echo "== Done in $(( ($(date +%s) - start) / 60 )) min: ${sha:0:7} tested here$($main && echo ", on main")$($release && echo ", released as $v")"
