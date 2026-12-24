import AppKit
import LaserdotKit
import SwiftUI

/// Acting on files (open, rename, Trash, move), the clean-up tray and review
/// mode — split out of LibraryModel.swift (0.1.39).
extension LibraryModel {
    // MARK: actions

    /// The self-test sees what would open instead of opening it.
    static var openHook: (([Hit]) -> Void)?

    /// Open with a chosen app (File ▸ Open With), not added to Recent Items.
    func open(_ hits: [Hit], with app: URL) {
        if let hook = Self.openHook { return hook(hits) }
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        NSWorkspace.shared.open(hits.map { URL(fileURLWithPath: $0.path) }, withApplicationAt: app, configuration: config)
    }

    /// Get Info (⌘I): the inspector shows the file's preview and details.
    func getInfo(_ hits: [Hit]) {
        if let h = hits.first, !selection.contains(h.path) { selectOne(h.path) }
        showInspector = true
    }

    /// Rename… (File menu, right-click): asks the new name, then renames
    /// (undoable).
    func renamePrompt(_ h: Hit, undo: UndoManager?) {
        // A name from its date and place, ready to take with Return (0.1.49,
        // the owner's redesign: "rename suggestions").
        let suggested = suggestedName(h)
        guard let name = SavedViews.askName(L("rename.title"), current: suggested ?? h.name,
                                            info: suggested.map { _ in String(format: L("rename.suggested"), h.name) })?
                .trimmingCharacters(in: .whitespaces),
              !name.isEmpty, name != h.name, !name.contains("/") else { return }
        rename(h, to: name, undo: undo)
    }

    func open(_ hits: [Hit]) {
        if let hook = Self.openHook { return hook(hits) }
        // Privacy (the owner: "disable recent items recording in apple menu"):
        // a file opened from here is not added to  ▸ Recent Items.
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        for h in hits {
            let url = URL(fileURLWithPath: h.path)
            if let app = NSWorkspace.shared.urlForApplication(toOpen: url) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func reveal(_ hits: [Hit]) {
        guard !hits.isEmpty else { return }
        Finder.reveal(hits.map { URL(fileURLWithPath: $0.path) })
    }

    func copyPaths(_ hits: [Hit]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hits.map(\.path).joined(separator: "\n"), forType: .string)
    }

    func quickLook(_ hits: [Hit]? = nil) {
        let list = hits ?? selectedHits
        guard let first = list.first else { return }
        // The files as they are on screen (Groups shows its own), and the
        // chosen file itself even when it is in none of them (a Clean Up
        // row): never another file in its place.
        var shown = shownHits
        if !shown.contains(where: { $0.path == first.path }) { shown = [first] }
        let urls = shown.map { URL(fileURLWithPath: $0.path) }
        let i = shown.firstIndex { $0.path == first.path } ?? 0
        QuickLook.shared.toggle(urls, at: i)
    }

    /// Several files at once (⌘-click, then ⌫ or the bottom bar's button):
    /// in the background, so hundreds don't freeze the window; one ⌘Z each.
    func trashSelected(_ hits: [Hit], undo: UndoManager?) {
        guard !hits.isEmpty else { return }
        trashInBackground(hits.map(\.path), undo: undo) { _, _ in }
    }

    /// Move to the Trash, undoable (⌘Z) through the window's undo manager.
    func trash(_ hits: [Hit], undo: UndoManager?) {
        trashPaths(hits.map(\.path), undo: undo)
    }

    /// Even one file goes off the main thread: a drive that stops answering
    /// must not freeze the window (the review).
    func trashPaths(_ paths: [String], undo: UndoManager?) {
        trashInBackground(paths, undo: undo) { _, _ in }
    }

    /// Many files to the Trash (duplicates) off the main thread — a drive
    /// may be slow — with macOS's own Trash call, undoable like `trashPaths`.
    /// `done` gets the paths that went and how many could not.
    /// `expect`: duplicates as the scan saw them — each is looked at again
    /// right before it moves, and one changed or replaced since stays.
    func trashInBackground(_ paths: [String], undo: UndoManager?, expect: [String: DuplicateFile] = [:],
                           check: ((String) -> Bool)? = nil,
                           done: @escaping (Set<String>, Int) -> Void) {
        guard !paths.isEmpty else { return done([], 0) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var moved: [(from: URL, to: URL)] = []
            var failed = 0
            for path in paths {
                if let e = expect[path], !Self.stillAsScanned(path, e) {
                    failed += 1
                    continue
                }
                if let check, !check(path) {
                    failed += 1
                    continue
                }
                let url = URL(fileURLWithPath: path)
                var out: NSURL?
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: &out)) != nil, let to = out as URL? {
                    moved.append((url, to))
                } else {
                    failed += 1
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                let gone = Set(moved.map(\.from.path))
                self.results.removeAll { gone.contains($0.path) }
                self.selection.subtract(gone)
                self.noteGone(gone)
                self.total -= UInt64(min(UInt64(gone.count), self.total))
                if !moved.isEmpty {
                    undo?.registerUndo(withTarget: self) { model in model.restore(moved, undo: undo) }
                    undo?.setActionName(L("action.trash"))
                }
                if failed == 0 {
                    self.notice = String(format: L("notice.trashed"), moved.count)
                } else {
                    self.trouble = String(format: L("notice.trashedSome"), moved.count, failed)
                }
                self.tellEngine(moved.map(\.from))
                DriveHistory.noteCleanup(trashed: moved.map(\.to))
                // The drives' Trash sizes change.
                Set(moved.compactMap { m -> String? in
                    let parts = m.from.path.split(separator: "/")
                    return parts.count > 2 && parts[0] == "Volumes" ? "/Volumes/" + parts[1] : nil
                }).forEach { DriveTrash.shared.refresh(mount: $0) }
                done(gone, failed)
            }
        }
    }

    /// The file is the one the scan saw: same size, date and inode (lstat,
    /// so a link put in its place is not followed).
    static func stillAsScanned(_ path: String, _ f: DuplicateFile) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & 0o170000) == 0o100000 else { return false }
        return UInt64(st.st_size) == f.size && Int64(st.st_mtimespec.tv_sec) == f.modified
            && (f.inode == 0 || UInt64(st.st_ino) == f.inode)
    }

    /// Undo: back where they were, off the main thread. What could not go
    /// back (its place taken, its drive gone) is named, not passed over.
    func restore(_ moved: [(from: URL, to: URL)], undo: UndoManager?) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var back: [(from: URL, to: URL)] = []
            var stuck: [(name: String, why: String)] = []
            for m in moved {
                do {
                    try FileManager.default.moveItem(at: m.to, to: m.from)
                    back.append(m)
                } catch {
                    let why = FileManager.default.fileExists(atPath: m.from.path) ? L("notice.restore.taken")
                        : FileManager.default.fileExists(atPath: m.to.path) ? L("notice.restore.cannot") : L("notice.restore.gone")
                    stuck.append((m.from.lastPathComponent, why))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if stuck.isEmpty {
                    self.notice = String(format: L("notice.restored"), back.count)
                } else {
                    let names = stuck.prefix(3).map { "\($0.name) (\($0.why))" }.joined(separator: ", ")
                        + (stuck.count > 3 ? String(format: L("notice.andMore"), stuck.count - 3) : "")
                    self.trouble = String(format: L("notice.restoredSome"), back.count, stuck.count, names)
                }
                if !back.isEmpty {
                    undo?.registerUndo(withTarget: self) { model in model.trashPaths(back.map(\.from.path), undo: undo) }
                }
                self.tellEngine(back.map(\.from))
                self.schedule(now: true, keepSelection: true)
            }
        }
    }

    // MARK: the clean-up tray

    func mark(_ hits: [Hit], _ action: TrayAction) {
        var next = tray // set once: one update, however many files
        for h in hits { next[h.path] = TrayItem(hit: h, action: action) }
        tray = next
    }

    func unmark(_ paths: [String]) {
        var next = tray
        paths.forEach { next[$0] = nil }
        tray = next
    }

    func clearTray() { tray = [:] }

    var trayBytes: UInt64 { tray.values.reduce(0) { $0 + $1.hit.size } }
    func trayCount(_ action: TrayAction) -> Int { tray.values.filter { $0.action == action }.count }

    /// "2 files for the Trash, 1 to move · 30 MB": no zero parts.
    var traySummary: String {
        let t = trayCount(.trash), m = trayCount(.move)
        var parts: [String] = []
        if t > 0 { parts.append(String(format: L("tray.forTrash"), countText(t, "file"))) }
        if m > 0 { parts.append(String(format: t > 0 ? L("tray.alsoMove") : L("tray.forMove"), t > 0 ? "\(m)" : countText(m, "file"))) }
        return parts.joined(separator: ", ") + " · " + bytesText(trayBytes)
    }

    /// Says what it does: "Move to Trash…", "Move…", or "Do Both…".
    var trayApplyTitle: String {
        let t = trayCount(.trash), m = trayCount(.move)
        return t > 0 && m > 0 ? L("tray.apply.both") : m > 0 ? L("tray.apply.move") : L("tray.apply.trash")
    }

    /// Apply the tray after one confirmation: the Trash for some, a folder
    /// (chosen now) for the others; one Undo puts everything back.
    func applyTray(undo: UndoManager?) {
        guard !tray.isEmpty else { return }
        let toTrash = tray.values.filter { $0.action == .trash }.map(\.hit.path)
        let toMove = tray.values.filter { $0.action == .move }.map(\.hit.path)
        let alert = NSAlert()
        alert.messageText = String(format: L("tray.confirm.title"), tray.count, bytesText(trayBytes))
        alert.informativeText = String(format: L("tray.confirm.detail"), toTrash.count, toMove.count)
        alert.addButton(withTitle: trayApplyTitle.replacingOccurrences(of: "…", with: ""))
        alert.addButton(withTitle: L("action.cancel"))
        guard alert.runFront() == .alertFirstButtonReturn else { return }
        var folder: URL?
        if !toMove.isEmpty {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = L("tray.moveHere")
            guard panel.runFront() == .OK, let url = panel.url else { return }
            folder = url
        }
        // Off the main thread (a tray of thousands must not freeze the
        // window); each part is undone on its own (Edit ▸ Undo twice). What
        // went leaves the tray; what could not stays in it, to try again.
        trashInBackground(toTrash, undo: undo) { [weak self] gone, _ in
            guard let self else { return }
            self.unmark(Array(gone))
            if let folder, !toMove.isEmpty {
                self.moveInBackground(toMove, to: folder, undo: undo) { moved in self.unmark(Array(moved)) }
            }
        }
    }

    /// Move files into a folder off the main thread (a move to another drive
    /// copies the whole file), undoable, then tell the engine.
    /// A move to a drive under way: how far, where to, and Stop (the
    /// critique: a big move said nothing until it ended).
    struct Moving: Equatable {
        var done: Int
        let total: Int
        let to: String
    }
    func stopMoving() { stopMove = true }

    /// `then` gets the paths that moved.
    func moveInBackground(_ paths: [String], to folder: URL, undo: UndoManager?, then: ((Set<String>) -> Void)? = nil) {
        guard moving == nil else { then?([]); return }
        let dest = placeName(folder.path)
        moving = Moving(done: 0, total: paths.count, to: dest)
        stopMove = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var moved: [(from: URL, to: URL)] = []
            var unplugged = false, stopped = false
            var lastShown = Date.distantPast
            for (i, path) in paths.enumerated() {
                if DispatchQueue.main.sync(execute: { self?.stopMove ?? true }) { stopped = true; break }
                // The drive went away: stop, and say so (a move between disks
                // copies first, so a file not yet moved stays where it was).
                if !FileManager.default.fileExists(atPath: folder.path) { unplugged = true; break }
                let from = URL(fileURLWithPath: path)
                var to = folder.appendingPathComponent(from.lastPathComponent)
                var n = 2
                while FileManager.default.fileExists(atPath: to.path) {
                    let base = from.deletingPathExtension().lastPathComponent, ext = from.pathExtension
                    to = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
                    n += 1
                }
                if (try? FileManager.default.moveItem(at: from, to: to)) != nil {
                    moved.append((from, to))
                } else if !FileManager.default.fileExists(atPath: folder.path) {
                    unplugged = true
                    break
                }
                if Date().timeIntervalSince(lastShown) > 0.25 {
                    lastShown = Date()
                    DispatchQueue.main.async { self?.moving?.done = i + 1 }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.moving = nil
                let gone = Set(moved.map(\.from.path))
                self.results.removeAll { gone.contains($0.path) }
                self.selection.subtract(gone)
                self.noteGone(gone)
                let movedText = countText(moved.count, "file")
                if unplugged {
                    self.trouble = String(format: L("cleanup.move.unplugged"), dest, movedText)
                } else if stopped {
                    self.notice = String(format: L("cleanup.move.stopped"), movedText, dest)
                } else {
                    self.notice = String(format: L("notice.moved"), moved.count)
                    if moved.count < paths.count {
                        self.trouble = String(format: L("notice.movedSome"), moved.count, paths.count - moved.count)
                    }
                }
                if !moved.isEmpty {
                    undo?.registerUndo(withTarget: self) { m in
                        let back = moved
                        DispatchQueue.global(qos: .userInitiated).async {
                            for b in back { try? FileManager.default.moveItem(at: b.to, to: b.from) }
                            DispatchQueue.main.async { m.tellEngine(back.flatMap { [$0.from, $0.to] }); m.schedule(now: true, keepSelection: true) }
                        }
                    }
                    undo?.setActionName(L("drive.moveHere.button"))
                }
                self.tellEngine(moved.flatMap { [$0.from, $0.to] })
                then?(gone)
            }
        }
    }

    /// A folder's place as the window names it: a drive's name, or the folder's.
    func placeName(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        if parts.first == "Volumes", parts.count > 1 { return parts[1] }
        return (path as NSString).lastPathComponent
    }

    // MARK: review mode

    func startReview() {
        guard !results.isEmpty else { return }
        sweep = nil
        let first = results.firstIndex { selection.contains($0.path) } ?? 0
        reviewIndex = first
        selectOne(results[first].path)
    }

    /// K, T, M in review mode: keep (takes it out of the tray), or mark for
    /// the Trash or a folder; then the next file.
    func reviewDecide(_ action: TrayAction?) {
        let items = reviewItems
        guard let i = reviewIndex, items.indices.contains(i) else { return }
        let h = items[i]
        if let action { mark([h], action) } else { unmark([h.path]) }
        reviewStep(1)
    }

    /// T (or Delete) in review mode: the file goes to the Trash now (Edit ▸
    /// Undo puts it back) and the next one shows at once; the Trash call runs
    /// off the main thread, a drive may be slow.
    func reviewTrash(undo: UndoManager?) {
        let items = reviewItems
        guard let i = reviewIndex, items.indices.contains(i) else { return }
        let h = items[i]
        unmark([h.path])
        let next = items.indices.contains(i + 1) ? items[i + 1].path : (i > 0 ? items[i - 1].path : nil)
        // Hidden at once; if the Trash refuses it, the next refresh finds it
        // still there and it comes back.
        noteGone([h.path])
        if var s = sweep {
            s.removeAll { $0.path == h.path }
            sweep = s
        } else {
            results.removeAll { $0.path == h.path }
        }
        reviewShow(next)
        trashInBackground([h.path], undo: undo) { [weak self] gone, _ in
            if gone.isEmpty { self?.schedule(now: true, keepSelection: true) }
        }
    }

    /// Review mode shows this file (or closes when there is none left).
    func reviewShow(_ path: String?) {
        let items = reviewItems
        guard let path, let at = items.firstIndex(where: { $0.path == path }) else {
            if items.isEmpty { reviewIndex = nil } else { reviewStep(0) }
            return
        }
        reviewIndex = at
        selectOne(path)
    }

    /// The folders changed: the engine lists them again at once.
    func tellEngine(_ urls: [URL]) {
        let folders = Set(urls.map { $0.deletingLastPathComponent().path })
        let engine = self.engine
        DispatchQueue.global(qos: .utility).async { folders.forEach { engine.touched(folder: $0) } }
    }
}
