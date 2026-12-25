# CLAUDE.md

Guidance for Claude Code when working in this repository.

## Project

**Laserdot+** — a Mac app with one window for reviewing a large collection of files on the drives that are plugged
in: see quickly what a file is when its name doesn't say, clear out junk, remove duplicates to save space. It is an
ordinary app (no menu-bar item, no global hotkey). Go engine (`laserdotd`, the single writer of each index) + a
SwiftUI window app that talks to it over a Unix socket.

The engine comes from `jamalxcode/laserdot-go` (Laserdot, the ⌥Space search tool), whose code, tests and history are
the reference: when changing the engine, read its docs (`docs/history/lessons-learned.md` especially).

## Key documents

- `docs/design.md` — the design: what the app is, the privacy rules, the window, the phases. The source of truth.
- `docs/how-it-works.md` — how it works now (keep current with every behaviour change).
- `CHANGELOG.md` — what's new, per version, in plain words (a new `## x.y.z` section releases that version).

## Non-negotiable rules

1. **Privacy: what Laserdot+ knows about a disk's files stays on that disk.** A drive's index, its fingerprints,
   thumbnails and histories live on the drive (`/Volumes/<name>/.laserdot/`). This Mac's own index lives on this
   Mac's disk (`~/Library/Application Support/laserdotplus/`). Nothing about a drive's files — names, paths, details —
   is ever written to this Mac: no logs with paths (`crash.Redact`), no fingerprints (`keepsFingerprint`), no
   "opened" records, no histories, no Quick Look thumbnails (they are cached by macOS; CI fails on
   `QLThumbnailGenerator`). App settings hold only view mode, sort and tile size. Read-only drives can't hold their
   index: it is kept on this Mac only until the drive leaves (and deleted then). `internal/core/privacy_test.go` and
   the self-test (which scans this Mac's data folder for a drive's file name) guard this.
2. **No network, ever — one exception.** The engine denies itself the network (sandbox) before anything else; the
   app has no network code (CI greps for it). **The exception** (the owner asked for "a check for updates", then "i
   want it to self update, not send me to a downloads page"): the bundled `laserdotplus-update-check`
   (`app/Sources/UpdateCheck`) asks github.com which Laserdot+ release is the latest (one HEAD request, ephemeral
   session, no cookies or cache), and on Install and Relaunch downloads that release's DMG from GitHub (redirects only
   to `*.githubusercontent.com`), checks it and swaps it in for the running copy (old one to the Trash). It sends
   nothing about the user or their files. It runs on Check for Updates… or once a day (on by default). On Windows
   the same helper is `windows/UpdateCheck` (the owner: "build the windows updater like the mac one"): it downloads
   the release's MSI, checks its upgrade code and version, and runs it once Laserdot+ has quit (Windows asks for
   permission), then reopens Laserdot+; CI fails on network code anywhere else in `windows/`. Do not widen
   this further. A photo's "Map ↗" link (owner's request, 0.1.42) only hands a Google Maps address to the web browser
   when clicked; the app makes no request.
   No telemetry.
3. **No AI.** Perceptual hashes and plain pixel measures are fine.
4. **Never deletes.** Files go to the Trash (undoable) or a folder, after a preview for bulk actions.
5. **The window never waits on a disk.** Nothing on the main thread touches a file: icons start as the type's,
   pictures and frames load off the main thread, a few at a time, only for rows that stay on screen.
6. **Only what's plugged in.** A writable drive is indexed by itself when connected; unplugged drives disappear.

## Layout

```
internal/…        the engine (from laserdot-go): fold, query, scan, watch, media, index, core, sandbox, ipc, daemon
cmd/laserdotd     the engine process (the app is its only client; there is no CLI)
app/Sources/LaserdotKit   engine client (socket, protocol), shared logic (no UI)
app/Sources/LaserdotPlus  the SwiftUI window app
app/scripts/      build-go.sh, bundle.sh (→ app/build/Laserdot+.app), make-dmg.sh, build-ffmpeg.sh, check-selftest.py
```

## Commands

```bash
go build ./... && go vet ./... && gofmt -l . && go test ./...
app/scripts/build-go.sh                      # laserdotd (macOS; `universal` for arm64+amd64)
(cd app && swift build && LASERDOTD=$PWD/build/go/laserdotd swift test)
VERSION=0.1.0 app/scripts/bundle.sh          # → app/build/Laserdot+.app
app/scripts/make-dmg.sh out/LaserdotPlus-0.1.0.dmg
app/scripts/ship-local.sh                  # on the owner's Mac: every CI check + self-test, then main + release (no GitHub Mac)
app/scripts/selftest.sh                    # the self-test alone (CI and ship-local.sh both run it)
```

Swift compiles only on macOS (CI). The self-test (`LASERDOT_SELFTEST`, `SelfTest.swift`) drives the real app in CI
and prints screenshots base64 in the job log (`=== SCREENSHOT name.png`); extend it for every visible change.

## Conventions

- **Local first** (the owner: "i want to avoid the github wait and do as much as possible locally"): when the owner's
  Mac is attached to the session, test, merge and release with `app/scripts/ship-local.sh` there, not GitHub's Macs.
  It marks the commit with the `local-mac` status, so CI skips the Mac job and `release.yml` stands down. GitHub's
  Macs are the fallback when the Mac is away. Since 2026-12-24 the owner's Mac (greyM3) is also the CI runner
  (`MAC_RUNNER`): every push is tested there, with no queue; the Mac must be on and logged in.
- Work on a branch; fast-forward `main` to a commit whose CI passed (a commit is tested once). When the owner says
  "merge when CI passes", put a `Ship-when-green: yes` line in the commit message: `ship.yml` fast-forwards main and
  starts the release as soon as that commit's CI passes (not for commits that change workflow files — merge those by
  hand).
- Push the code as soon as it builds and its tests pass here, then write the docs while CI's Mac runs. Think through
  what differs on macOS before pushing (`GOOS=darwin go vet ./...` type-checks it; it does not run it): on 2026-12-23
  a test drive (a folder) got its disk's volume UUID on macOS only, and a whole Mac run was spent finding that out.
- Commit as the owner: `git -c user.name="jamal xcode" -c user.email="j.mutawa@gmail.com" commit`.
- User-facing strings in English (`app/Sources/LaserdotPlus/Resources/en.lproj`). The owner: "focus on English,
  multi languages will be done at a later stage" — new strings need no Arabic for now (the existing `ar.lproj` stays;
  a missing key there falls back to English).
- Keep `docs/design.md` and `docs/how-it-works.md` in sync with behaviour.
