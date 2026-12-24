import AppKit
import LaserdotKit
import UniformTypeIdentifiers

/// CI drives the real app (LASERDOT_SELFTEST=<folder for the report>,
/// LASERDOT_SELFTEST_FOLDER=<fixtures>): it indexes the fixtures, searches,
/// ticks filters, switches views, selects a video, moves a file to the
/// Trash and back, and writes report.json and screenshots that
/// app/scripts/check-selftest.py judges.
enum SelfTest {
    static var outDir: URL? {
        guard let p = ProcessInfo.processInfo.environment["LASERDOT_SELFTEST"], !p.isEmpty else { return nil }
        return URL(fileURLWithPath: p)
    }
    static var active: Bool { outDir != nil }
}

final class SelfTestRunner {
    let model: LibraryModel
    let drives: DrivesModel
    let out: URL
    /// The fixtures, as the engine spells them (/var is /private/var on macOS).
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LASERDOT_SELFTEST_FOLDER"] ?? "")
        .resolvingSymlinksInPath().path
    var report: [String: Any] = [:]
    var shots: [String] = []
    let undo = UndoManager()
    let started = Date()

    init(model: LibraryModel, drives: DrivesModel, out: URL) {
        self.model = model
        self.drives = drives
        self.out = out
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    func run() {
        // A hard stop: a stuck step still writes the report (a run-loop
        // timer in the common modes, so it fires during mouse tracking too).
        let stop = Timer(timeInterval: 340, repeats: false) { [weak self] _ in self?.finish("timed out") }
        RunLoop.main.add(stop, forMode: .common)
        waitFor(60, { self.model.status?.running == true }) { ok in
            guard ok else { return self.finish("the engine did not start") }
            DispatchQueue.global().async {
                _ = try? self.model.engine.index(path: self.folder)
                DispatchQueue.main.async { self.steps() }
            }
        }
    }

    private func steps() {
        model.schedule(now: true)
        // A second, short run in Arabic (right to left): the main window only.
        if ProcessInfo.processInfo.environment["LASERDOT_SELFTEST_QUICK"] != nil {
            waitFor(30, { self.model.results.count >= 3 }) { _ in
                self.after(3) {
                    self.shot("arabic")
                    self.finish("")
                }
            }
            return
        }
        waitFor(30, { self.model.results.count >= 3 && !self.model.groups.isEmpty }) { _ in
            self.report["all_count"] = self.model.results.count
            self.report["groups"] = self.model.groups.map(\.id)
            // After the window has drawn them (0.1.40: the list was taken
            // showing 0 files, and dark mode while "trip" was being typed).
            self.after(1) {
                self.shot("list")
                // The same window in dark mode.
                NSApp.appearance = NSAppearance(named: .darkAqua)
                self.after(1) {
                    self.shot("dark")
                    NSApp.appearance = nil
                    // Typing narrows.
                    self.model.text = "trip"
                    self.waitFor(10, { !self.model.results.isEmpty && self.model.results.allSatisfy { $0.name.lowercased().contains("trip") } }) { _ in
                        self.report["typed"] = self.model.results.map(\.name).sorted()
                        self.searchHelp()
                    }
                }
            }
        }
    }

    /// The search's help (0.1.36): matched letters in bold, suggestions
    /// while typing, a way out of nothing found, Find Similar.
    private func searchHelp() {
        report["highlighted"] = model.results.filter { !$0.match.isEmpty }.count
        after(1) {
            self.shot("highlight")
            self.model.text = "kind:vi"
            self.waitFor(10, { !self.model.suggestions.isEmpty }) { _ in
                self.report["suggestions"] = self.model.suggestions.map(\.insert)
                // The rest of the word in grey; Tab fills it in, as → does.
                self.report["completion"] = self.model.completion?.rest ?? ""
                self.report["arrow_mid_word"] = self.model.searchKey(124, caretAtEnd: false)
                self.shot("suggest")
                _ = self.model.searchKey(48, caretAtEnd: true)
                self.report["picked"] = self.model.text
                self.model.text = "trip kind:video"
                self.waitFor(10, { !self.model.ways.isEmpty }) { _ in
                    self.report["ways"] = self.model.ways.map(\.removed)
                    self.after(0.5) {
                        self.shot("relax")
                        if let w = self.model.ways.first(where: { $0.removed == "kind:video" }) { self.model.take(w) }
                        self.waitFor(10, { !self.model.searching && !self.model.results.isEmpty }) { _ in
                            self.report["relaxed_text"] = self.model.text
                            self.model.text = "VID_2034"
                            self.waitFor(10, { self.model.results.contains { $0.name == "VID_2034.mp4" } }) { _ in
                                if let v = self.model.results.first(where: { $0.name == "VID_2034.mp4" }) { self.model.findSimilar(v) }
                                self.waitFor(10, { self.model.text != "VID_2034" && !self.model.searching && self.model.results.contains { $0.name == "VID_2034.mp4" } }) { ok in
                                    self.report["similar"] = ok ? self.model.text : ""
                                    self.model.text = ""
                                    self.filters()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Compare Places: this Mac's videos against the drive's.
    private func comparePlaces() {
        model.place = .everywhere
        model.toggle("kind", "kind:video", label: "Videos")
        let engine = model.engine
        DispatchQueue.global(qos: .userInitiated).async {
            let a = try? engine.compare(a: "local", b: "LDPlus", scope: "kind:video", mode: "only_b")
            DispatchQueue.main.async {
                self.report["compare_only_a"] = Int(a?.onlyA ?? 0)
                self.report["compare_only_b"] = a?.files.map(\.name) ?? []
                self.model.showCompare = true
                self.after(4) {
                    self.shot("compare")
                    self.model.showCompare = false
                    self.after(1) { self.scale() }
                }
            }
        }
    }

    private func filters() {
        waitFor(10, { self.model.groups.contains { $0.id == "kind" } }) { _ in
            let kind = self.model.groups.first { $0.id == "kind" }
            self.report["kind_options"] = kind?.options.map(\.token) ?? []
            self.model.toggle("kind", "kind:image")
            self.waitFor(10, { !self.model.results.isEmpty && self.model.results.allSatisfy { $0.kind == "image" } }) { _ in
                self.report["filtered_kinds"] = Array(Set(self.model.results.map(\.kind)))
                self.report["filtered_query"] = self.model.effectiveQuery
                // The chosen kind stays in the row of kind buttons, ticked.
                let on = self.model.chosenTokens
                self.report["kind_ticked"] = (self.model.groups.first { $0.id == "kind" }?.options ?? [])
                    .filter { !$0.isExcluded && ($0.isSelected || on.contains($0.token)) }.map(\.token)
                self.shot("filtered")
                self.model.viewMode = .grid
                self.after(2) {
                    self.shot("grid")
                    // Drag-to-select: a box drawn from the top-left corner across
                    // the first row of tiles (as laid out on screen) selects them.
                    self.model.selection = []
                    let frames = MarqueeSelect.lastFrames
                    if let first = frames.values.min(by: { ($0.minY, $0.minX) < ($1.minY, $1.minX) }) {
                        let box = CGRect(x: first.minX - 4, y: first.minY - 4, width: first.width * 2.2, height: first.height * 0.5)
                        self.model.selection = Set(MarqueeSelect.touched(frames, by: box))
                    }
                    // Clicks, as the mouse makes them: a click selects one,
                    // ⌘-click adds another, ⌘-click again takes it out; a drag
                    // from empty space draws a box.
                    let tiles = frames.sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
                    if let v = MouseCatcherView.current, tiles.count >= 2 {
                        let a = tiles[0], b = tiles[1]
                        let ca = CGPoint(x: a.value.midX, y: a.value.midY), cb = CGPoint(x: b.value.midX, y: b.value.midY)
                        v.simulate(.leftMouseDown, at: ca); v.simulate(.leftMouseUp, at: ca)
                        let one = self.model.selection == [a.key]
                        v.simulate(.leftMouseDown, at: cb, flags: .command); v.simulate(.leftMouseUp, at: cb, flags: .command)
                        let two = self.model.selection == [a.key, b.key]
                        v.simulate(.leftMouseDown, at: ca, flags: .command); v.simulate(.leftMouseUp, at: ca, flags: .command)
                        let back = self.model.selection == [b.key]
                        self.report["clicks"] = [one, two, back]
                        // A double click whose second click lands on another
                        // file (the files moved) opens the first one's.
                        var opened: [String] = []
                        LibraryModel.openHook = { opened += $0.map(\.path) }
                        v.simulate(.leftMouseDown, at: ca); v.simulate(.leftMouseUp, at: ca)
                        v.simulate(.leftMouseDown, at: cb, clicks: 2); v.simulate(.leftMouseUp, at: cb, clicks: 2)
                        LibraryModel.openHook = nil
                        self.report["double_click_opens_first"] = opened == [a.key]
                        // → moves the selection to the next file.
                        v.simulate(.leftMouseDown, at: ca); v.simulate(.leftMouseUp, at: ca)
                        v.move(124)
                        self.report["arrow_moves"] = self.model.selection == [b.key]
                        let from = CGPoint(x: a.value.minX - 3, y: a.value.minY - 3)
                        let to = CGPoint(x: b.value.midX, y: b.value.midY)
                        v.simulate(.leftMouseDown, at: from)
                        v.simulate(.leftMouseDragged, at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
                        v.simulate(.leftMouseDragged, at: to)
                        self.report["drag_box"] = self.model.selection.count
                        v.simulate(.leftMouseUp, at: to)
                    }
                    self.model.selection = Set(MarqueeSelect.touched(frames, by: {
                        guard let first = frames.values.min(by: { ($0.minY, $0.minX) < ($1.minY, $1.minX) }) else { return .zero }
                        return CGRect(x: first.minX - 4, y: first.minY - 4, width: first.width * 2.2, height: first.height * 0.5)
                    }()))
                    self.after(0.5) {
                    self.report["marquee_count"] = self.model.selection.count
                    self.shot("marquee")
                    // A click put in the event queue, as macOS delivers a real one
                    // (hit-testing through SwiftUI's layers).
                    self.model.selection = []
                    let firstTile = MarqueeSelect.lastFrames.min { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
                    if let v = MouseCatcherView.current, let t = firstTile {
                        v.postClick(at: CGPoint(x: t.value.midX, y: t.value.midY))
                    }
                    self.after(1) {
                    self.report["window_click"] = firstTile.map { self.model.selection == [$0.key] } ?? false
                    // ⌘-click another, through the event queue too, and move
                    // the pointer on: both stay selected (the owner: the
                    // selection went as soon as the cursor moved).
                    let second = MarqueeSelect.lastFrames.sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }.dropFirst().first
                    if let v = MouseCatcherView.current, let s = second {
                        v.postClick(at: CGPoint(x: s.value.midX, y: s.value.midY), flags: .command, thenMove: true)
                    }
                    self.after(1.5) {
                    self.report["window_cmd_click"] = self.model.selection.count
                    self.report["selection_trace"] = LibraryModel.selectionTrace
                    self.model.clearFilters()
                    self.model.viewMode = .sheet
                    self.after(3) {
                        self.shot("sheet")
                        // Groups (0.1.37): the files under headings, by kind.
                        self.model.groupBy = "kind"
                        self.model.viewMode = .groups
                        self.waitFor(15, { !self.model.groupsLoading && !self.model.hitGroups.isEmpty }) { _ in
                            self.after(2) {
                                self.shot("groups")
                                self.report["group_labels"] = self.model.hitGroups.map(\.label)
                                self.model.groupBy = "month"
                                // Preview (0.1.48): a picture big, the strip under it.
                                self.model.viewMode = .preview
                                if let img = self.model.results.first(where: { $0.kind == "image" }) { self.model.selectOne(img.path) }
                                self.after(3) {
                                    self.shot("preview")
                                    self.report["preview_mode"] = self.model.viewMode.rawValue
                                    self.model.viewMode = .list
                                    self.details()
                                }
                            }
                        }
                    }
                    }
                    }
                    }
                }
            }
        }
    }

    private func details() {
        waitFor(10, { self.model.results.contains { $0.kind == "video" } }) { _ in
            guard let v = self.model.results.first(where: { $0.kind == "video" }) else { return self.trash() }
            self.model.selection = [v.path]
            self.waitFor(15, { self.model.details?.path == v.path }) { _ in
                self.report["details_sections"] = self.model.details?.sections.map(\.id) ?? []
                self.report["dates_keys"] = self.model.details?.sections.first { $0.id == "dates" }?.rows.map(\.key) ?? []
                self.after(3) { // the storyboard's frames
                    self.shot("details")
                    self.browse(v)
                }
            }
        }
    }

    /// Browsing (0.1.37): a detail followed, a folder summed up, the files
    /// related to a picture, pictures that look like it, the odd ones out.
    private func browse(_ video: Hit) {
        let rows = model.details?.sections.filter { $0.id != "dates" }.flatMap(\.rows) ?? []
        let link = rows.first { $0.key == "video.codec" }?.filter ?? rows.first { $0.filter != nil }?.filter ?? ""
        report["detail_link"] = link
        model.follow(link, adding: false)
        waitFor(10, { self.model.text == link && !self.model.searching && self.model.results.contains { $0.path == video.path } }) { ok in
            self.report["link_finds_file"] = ok && !link.isEmpty
            self.after(1) {
            self.shot("link")
            // The fixtures' folders ("photos" alone means pictures).
            // Followed like a click: the folder becomes a pill, not its path in the box (0.1.41).
            self.model.follow(LibraryModel.inFolder(self.folder) + " kind:folder", adding: false)
            self.report["folder_text"] = self.model.text
            self.report["folder_pill"] = self.model.pills.first { $0.group?.hasPrefix("follow:") == true }?.label ?? ""
            self.waitFor(10, { !self.model.searching && self.model.results.contains { $0.isDir && $0.name == "Photos" } }) { _ in
                guard let photos = self.model.results.first(where: { $0.isDir && $0.name == "Photos" }) else { return self.related() }
                self.model.selectOne(photos.path)
                self.waitFor(10, { self.model.folderSummary?.path == photos.path }) { _ in
                    self.report["summary_files"] = Int(self.model.folderSummary?.files ?? 0)
                    self.report["summary_kinds"] = self.model.folderSummary?.kinds.map(\.kind) ?? []
                    self.after(1) {
                        self.shot("folder")
                        self.mapLink()
                    }
                }
            }
            }
        }
    }

    /// A picture taken somewhere: its place, and a short "Map ↗" that opens
    /// Google Maps in the browser (0.1.42; not clicked here).
    private func mapLink() {
        model.clearFilters()
        model.text = "beach"
        waitFor(10, { !self.model.searching && self.model.results.contains { $0.name == "beach trip.jpg" } }) { _ in
            guard let h = self.model.results.first(where: { $0.name == "beach trip.jpg" }) else { return self.related() }
            self.model.selectOne(h.path)
            self.waitFor(10, { self.model.details?.path == h.path }) { _ in
                let loc = self.model.details?.sections.flatMap(\.rows).first { $0.key == "photo.location" }
                self.report["map_location"] = loc.map { DetailsView.shortPlace($0.value) } ?? ""
                self.report["map_url"] = loc.flatMap { DetailsView.mapURL($0.value)?.absoluteString } ?? ""
                self.report["map_browser"] = NSWorkspace.shared.urlForApplication(toOpen: .html)?.lastPathComponent ?? ""
                self.after(1) {
                    self.shot("map")
                    self.related()
                }
            }
        }
    }

    private func related() {
        model.clearFilters() // the folder pill
        model.text = "IMG_0001"
        waitFor(10, { !self.model.searching && self.model.results.contains { $0.name == "IMG_0001.png" } }) { _ in
            guard let img = self.model.results.first(where: { $0.name == "IMG_0001.png" }) else { return self.odd() }
            self.related(img)
        }
    }

    private func related(_ img: Hit) {
        model.selectOne(img.path)
        waitFor(15, { !self.model.related.isEmpty }) { _ in
            self.report["related"] = self.model.related.map { $0.hit.name + " " + $0.reason }
            self.after(2) {
                self.shot("related")
                self.model.looksLike(img)
                self.waitFor(30, { self.model.looks?.running == false }) { _ in
                    self.report["looks"] = self.model.results.map(\.name)
                    self.report["looks_checked"] = Int(self.model.looks?.result?.checked ?? 0)
                    self.after(2) {
                        self.shot("looks")
                        self.model.closeLooks()
                        self.odd()
                    }
                }
            }
        }
    }

    private func odd() {
        model.openWorth(.odd)
        model.odd.scan(place: "")
        waitFor(20, { self.model.odd.phase == .done }) { _ in
            self.report["odd"] = self.model.odd.items.map { $0.hit.name + " " + $0.reason }
            self.after(1) {
                self.shot("odd")
                self.model.showDupes = false
                self.model.text = ""
                self.waitFor(10, { !self.model.searching && self.model.results.count >= 8 }) { _ in self.ranges() }
            }
        }
    }

    /// Exploring (0.1.38): a range slider, what files have in common, Find
    /// Similar by name and by a place a text file can't have.
    private func ranges() {
        model.showRanges = true
        waitFor(15, { self.model.histograms.count == 4 }) { _ in
            self.report["range_fields"] = self.model.histograms.filter { !$0.value.bins.isEmpty }.keys.sorted()
            guard let h = self.model.histograms["fsize"], let i = h.bins.firstIndex(where: { $0.count > 0 }) else { return self.common() }
            self.model.chooseRange("fsize", h, from: i, to: i)
            self.waitFor(10, { self.model.rangeToken("fsize") != nil && !self.model.searching }) { _ in
                self.after(1) {
                    self.report["range_token"] = self.model.rangeToken("fsize") ?? ""
                    self.report["range_bar"] = Int(h.bins[i].count)
                    self.report["range_found"] = Int(self.model.total)
                    self.shot("ranges")
                    self.model.setRange("fsize", token: nil, label: "")
                    self.model.showRanges = false
                    self.common()
                }
            }
        }
    }

    private func common() {
        model.text = "IMG_000"
        waitFor(10, { !self.model.searching && self.model.results.filter { $0.name.hasPrefix("IMG_000") }.count >= 3 }) { _ in
            let imgs = Array(self.model.results.filter { $0.name.hasPrefix("IMG_000") }.prefix(3))
            self.model.showCommon(imgs)
            self.waitFor(15, { self.model.common?.loading == false && self.model.common?.count != nil }) { _ in
                self.report["common_fields"] = self.model.common?.facts.map(\.field) ?? []
                self.report["common_count"] = Int(self.model.common?.count ?? 0)
                self.after(1) {
                    self.shot("common")
                    self.model.applyCommon()
                    self.waitFor(10, { !self.model.searching && self.model.results.contains { $0.name == "IMG_0002.png" } }) { ok in
                        self.report["common_applied"] = ok
                        self.similarBy(imgs.first)
                    }
                }
            }
        }
    }

    private func similarBy(_ img: Hit?) {
        guard let img else { return trash() }
        model.findSimilar(img, by: "name")
        waitFor(10, { self.model.text == "img" && !self.model.searching && self.model.results.contains { $0.name == "IMG_0005.png" } }) { ok in
            self.report["similar_name"] = ok ? self.model.text : ""
            // A text file says no place: a note says so, the search stays.
            self.model.text = "rome trip"
            self.waitFor(10, { !self.model.searching && self.model.results.contains { $0.name == "rome trip.txt" } }) { _ in
                guard let txt = self.model.results.first(where: { $0.name == "rome trip.txt" }) else { return self.trash() }
                self.model.notice = nil
                self.model.findSimilar(txt, by: "place")
                self.waitFor(10, { self.model.notice != nil }) { _ in
                    self.report["similar_cannot"] = self.model.notice ?? ""
                    self.model.text = ""
                    self.waitFor(10, { !self.model.searching && self.model.results.count >= 8 }) { _ in self.trash() }
                }
            }
        }
    }

    private func trash() {
        let victim = folder + "/trashme.txt"
        model.trashPaths([victim], undo: undo)
        // Off the main thread now (a slow drive must not freeze the window).
        waitFor(10, { !FileManager.default.fileExists(atPath: victim) && self.undo.canUndo }) { _ in
            self.report["trashed"] = !FileManager.default.fileExists(atPath: victim)
            self.report["trash_hidden"] = !self.model.results.contains { $0.path == victim }
            self.undo.undo()
            self.waitFor(10, { FileManager.default.fileExists(atPath: victim) }) { _ in
                self.report["restored"] = FileManager.default.fileExists(atPath: victim)
                self.selectAllAfterTrash(victim)
            }
        }
    }

    private func selectAllAfterTrash(_ victim: String) {
        // Select All: every file of the place, loaded first if need be —
        // once the list has settled after the Trash and Undo.
        waitFor(15, { self.model.results.contains { $0.path == victim } && self.model.results.count == Int(self.model.total) }) { _ in
            self.model.selectAll()
            self.waitFor(10, { self.model.selection.count == Int(self.model.total) }) { _ in
                self.report["select_all"] = self.model.selection.count == Int(self.model.total) && self.model.total > 0
                self.model.selection = []
                self.duplicates()
            }
        }
    }

    /// Find Duplicates over everything: the fixtures' pictures are one
    /// picture at four sizes (the app icon), so a "same picture" group shows.
    private func duplicates() {
        model.showDupes = true
        model.dupes.similar = true
        model.dupes.minMB = 0 // the fixtures are small
        model.dupes.scan(scope: model.dupes.scope(place: ""))
        waitFor(60, { self.model.dupes.phase == .done }) { _ in
            self.report["dupes_groups"] = self.model.dupes.groups.count
            self.report["dupes_problem"] = self.model.dupes.problem ?? ""
            // Keep ▸ The Oldest Copy: one copy kept per group, the oldest.
            let d = self.model.dupes
            d.apply(.oldest)
            self.report["keep_oldest"] = !d.groups.isEmpty && d.groups.allSatisfy { g in
                let kept = g.files.filter { d.keep.contains($0.path) }
                return kept.count == 1 && kept[0].modified == g.files.map(\.modified).min()
            }
            d.apply(.best)
            self.after(2) {
                self.shot("duplicates")
                self.junk()
            }
        }
    }

    /// Clean Up ▸ Junk over this Mac's folders: the fixtures hold a .DS_Store,
    /// a download left unfinished two days ago and an empty folder.
    private func junk() {
        model.openWorth(.junk)
        // Look Deeper: the whole walk (the scale step below checks the quick
        // look from the index).
        model.junk.scan(roots: model.status?.folders ?? [], deeper: true)
        waitFor(60, { self.model.junk.phase == .done }) { _ in
            self.report["junk_whys"] = Array(Set(self.model.junk.items.map(\.why))).sorted()
            self.after(1) {
                self.shot("junk")
                self.worth()
            }
        }
    }

    /// Worth a Look ▸ Look at All (0.1.39): every reason looked for at once,
    /// each with its count in the reasons' row; nothing selected, the side
    /// panel shows the space each could free.
    private func worth() {
        report["cleanup_tabs"] = CleanupTab.allCases.map(\.rawValue)
        model.selection = []
        model.lookForAll()
        waitFor(30, { WorthReason.allCases.allSatisfy { $0.found(in: self.model) != nil } }) { ok in
            self.report["worth_all_done"] = ok
            var found: [String: Int] = [:]
            for r in WorthReason.allCases { found[r.rawValue] = r.found(in: self.model)?.count ?? -1 }
            self.report["worth_found"] = found
            self.report["worth_looked_here"] = self.model.worthLookedAt == self.model.place
            self.after(1) {
                self.shot("worth")
                // Clean Up ▸ Space: the folders by size.
                self.model.openCleanup(.space)
                self.waitFor(20, { !self.model.space.items.isEmpty }) { _ in
                    self.report["space_items"] = self.model.space.items.count
                    // Everywhere: each plugged-in drive is a row of its own (0.1.41).
                    self.report["space_everywhere"] = self.model.place == .everywhere
                    self.report["space_drives"] = self.model.space.items.filter(\.drive).map(\.name)
                    self.after(1) {
                        self.shot("space")
                        self.model.showDupes = false
                        self.review()
                    }
                }
            }
        }
    }

    private func review() {
        // Review mode: T marks for the Trash (into the tray), K keeps.
        model.startReview()
        model.reviewDecide(.trash)
        model.reviewDecide(nil)
        report["tray_count"] = model.tray.count
        report["tray_summary"] = model.traySummary
        report["tray_button"] = model.trayApplyTitle
        report["review_index"] = model.reviewIndex ?? -1
        after(2) {
            self.shot("review")
            self.model.reviewIndex = nil
            self.after(1) {
                self.shot("tray")
                self.model.clearTray()
                self.sweep()
            }
        }
    }

    /// "What is this?": only the unclear names (IMG_000x, VID_2034), each
    /// with a suggested name once its details are read.
    private func sweep() {
        model.clearFilters()
        // The kinds' colour-blind-safe colours: each its own; file types take their kind's.
        report["kind_colors"] = Set(["video", "image", "audio", "document", "folder", "archive"].map { "\(Palette.kind($0))" }).count
        report["type_kinds"] = ["mp4", "png", "txt", "csv", "mp3", "zip"].map(Palette.kind(ofExtension:))
        report["range_flat_text"] = RangesBar.flatText("duration", nil)
        // 0.1.47, the redesign: the path's folders map to their real places,
        // a disk's fullness, a nearly full one turns red, Drive Health reads
        // this Mac's disk.
        report["crumbs"] = PathCrumbs.crumbs("/Volumes/LDPlus/Movies/a.mp4").map { $0.name + "=" + $0.path }
        report["used_text"] = Sidebar.usedText(total: 1000, free: 10)
        report["full_bar"] = [FullBar.isFull(total: 100, free: 5), FullBar.isFull(total: 100, free: 50)]
        report["health_fs"] = DriveHealthView.read(mount: "/", name: "Mac").fs
        // 0.1.46's words: every view named, the new hints written.
        report["ease_words"] = (ViewMode.shown.map { "view." + $0.word } + ["details.chooseFile", "views.emptyHint", "cleanup.noneChosen",
                                                                      "act.mark", "health.title", "drive.usedOf", "details.fold.file", "tray.title", "copies.tag", "view.preview"])
            .filter { L($0) == $0 }
        // One way of writing dates (0.1.41, the owner: "ddmmyy 24 hours time").
        report["date_text"] = dateText(1_700_000_000) // 14/11/23, 22:13 UTC
        report["date_today"] = dateText(Int64(Date().timeIntervalSince1970))
        waitFor(10, { self.model.results.count >= 10 }) { _ in
            self.model.startSweep()
            self.report["sweep_names"] = self.model.sweep?.map(\.name).sorted() ?? []
            // The fixtures hold no real details (no date taken, title or
            // camera): once the first one's details are read, no name is offered.
            self.waitFor(15, { self.model.sweep?.first.map { h in self.model.details?.path == h.path } ?? false }) { ok in
                self.report["sweep_details_read"] = ok
                self.report["sweep_suggestion"] = self.model.sweep?.first.flatMap { self.model.suggestedName($0) } ?? ""
                self.after(2) {
                    self.shot("sweep")
                    // Out of What Is This? (0.1.41: "place" showed it still).
                    self.model.reviewIndex = nil
                    self.model.sweep = nil
                    self.thisMac()
                }
            }
        }
    }

    private func thisMac() {
        model.allChoices = true // the "place" screenshot shows all the choices
        report["inspector_shown"] = model.showInspector
        let lookedForJunk = model.junk.phase == .done
        model.place = .thisMac
        // Another place: the last place's clean-up lists are not shown again
        // (0.1.44). Junk was looked for above, so its list was done.
        report["cleanup_forgotten"] = lookedForJunk && model.junk.items.isEmpty && model.junk.phase == .idle
        let gone = folder + "/Trips/2023/rome trip.txt"
        // Matched by its end: the engine may spell the folder differently
        // (/var or /private/var).
        let isGone: (Hit) -> Bool = { $0.path.hasSuffix("/Trips/2023/rome trip.txt") }
        waitFor(10, { self.model.results.contains(where: isGone) }) { _ in
            self.report["this_mac_count"] = self.model.results.count
            // The chosen place shows in the search box as a pill.
            self.report["place_pill"] = self.model.pills.first { $0.isPlace }?.label ?? ""
            // All the choices: what can be chosen leads, what cannot is small.
            let arranged = RefineLogic.arranged(self.model.openGroups)
            self.report["choices_arranged"] = arranged.allSatisfy { g in
                guard let dead = g.options.firstIndex(where: { $0.count == 0 }) else { return true }
                return g.options[dead...].allSatisfy { $0.count == 0 }
            }
            self.report["place_screen"] = self.model.sweep == nil && self.model.reviewIndex == nil && !self.model.showDupes
            self.after(1) {
            self.shot("place")
            self.model.allChoices = false
            self.report["drives"] = self.drives.drives.map(\.name)
            // Deleted behind the app's back (as in Finder): it leaves the list.
            self.report["external_listed"] = self.model.results.contains(where: isGone)
            // Paths read like Finder's: no /private, no system folders.
            self.report["friendly_path"] = friendlyPath(gone)
            self.report["external_paths"] = self.model.results.map(\.path).filter { $0.contains("trip") }
            try? FileManager.default.removeItem(atPath: gone)
            self.waitFor(25, { !self.model.results.contains(where: isGone) }) { ok in
                self.report["external_delete"] = ok
                self.driveDelete()
            }
            }
        }
    }

    /// On the plugged-in drive (exFAT, like the owner's T5 EVO): a file
    /// deleted behind the app's back leaves the list too.
    private func driveDelete() {
        model.place = .drive("LDPlus")
        let isSpare: (Hit) -> Bool = { $0.path.hasSuffix("/Movies/spare.webm") }
        waitFor(40, { self.model.results.contains(where: isSpare) }) { listed in
            self.report["drive_listed"] = listed
            if let p = self.model.results.first(where: isSpare)?.path { try? FileManager.default.removeItem(atPath: p) }
            self.waitFor(25, { !self.model.results.contains(where: isSpare) }) { ok in
                self.report["drive_delete"] = listed && ok
                // A view saved on the drive is kept on the drive, and nowhere on this Mac.
                self.model.toggle("kind", "kind:video", label: "Videos")
                self.model.views.save(self.model.currentView(named: "Drive videos"))
                let onDrive = URL(fileURLWithPath: "/Volumes/LDPlus/.laserdot/views.json")
                let onMac = URL(fileURLWithPath: self.model.engine.dbPath).deletingLastPathComponent().appendingPathComponent("views.json")
                self.waitFor(5, { FileManager.default.fileExists(atPath: onDrive.path) }) { saved in
                    let macText = (try? String(contentsOf: onMac, encoding: .utf8)) ?? ""
                    self.report["view_on_drive"] = saved && !macText.contains("Drive videos")
                    self.integrity()
                }
            }
        }
    }

    /// Broken Files runs over everything; on the test drive, fingerprints are
    /// saved (on the drive) and checked: no damage.
    private func integrity() {
        model.broken.scan(place: "")
        let engine = model.engine
        DispatchQueue.global(qos: .userInitiated).async {
            let saved = try? engine.saveChecksums(mount: "/Volumes/LDPlus")
            let checked = try? engine.checkChecksums(mount: "/Volumes/LDPlus")
            DispatchQueue.main.async {
                self.report["checksums_saved"] = Int(saved?.files ?? 0)
                self.report["checksums_damage"] = checked.map { $0.damaged.count } ?? -1
                self.report["checksums_on_drive"] = FileManager.default.fileExists(atPath: "/Volumes/LDPlus/.laserdot/checksums.bin")
                self.waitFor(20, { self.model.broken.phase == .done }) { _ in
                    self.report["broken_ran"] = self.model.broken.phase == .done && self.model.broken.problem == nil
                    self.comparePlaces()
                }
            }
        }
    }

    /// At a real drive's scale (the critique: every freeze the owner met passed
    /// this test, which had a dozen files): 40,000 files, half of them empty
    /// (Junk finds tens of thousands), plus hidden "._" files; indexed, then
    /// searched, all selected, Junk run — the window must never stall.
    private func scale() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ldp-scale-\(UUID().uuidString.prefix(8))")
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            for d in 0..<200 {
                let folder = dir.appendingPathComponent(String(format: "Folder %03d", d))
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                for f in 0..<200 {
                    let data = f % 2 == 0 ? Data() : Data("x".utf8)
                    fm.createFile(atPath: folder.appendingPathComponent(String(format: "clip %03d.txt", f)).path, contents: data)
                    if f % 8 == 0 { fm.createFile(atPath: folder.appendingPathComponent(String(format: "._clip %03d.txt", f)).path, contents: Data("j".utf8)) }
                }
            }
            DispatchQueue.main.async {
                _ = FreezeWatch.takeLongest()
                let started = Date()
                self.model.clearFilters()
                self.model.index(folder: dir.path)
                self.waitFor(180, { self.model.status?.indexing == nil && self.model.total >= 40_000 && Date().timeIntervalSince(started) > 5 }) { indexed in
                    self.report["scale_indexed"] = indexed
                    self.report["scale_files"] = Int(self.model.total)
                    self.model.text = "clip"
                    // The search for "clip" itself must be done (a search that
                    // lands after Select All rightly clears the selection):
                    // past the typing pause, then not searching.
                    self.after(1.5) {
                    self.waitFor(30, { !self.model.searching && self.model.total >= 40_000 }) { _ in
                        self.model.selectAll()
                        self.waitFor(30, { self.model.selection.count >= 40_000 }) { _ in
                            self.report["scale_selected"] = self.model.selection.count
                            self.model.junk.scan(roots: [dir.path], deeper: false)
                            self.waitFor(120, { self.model.junk.phase == .done }) { _ in
                                self.report["scale_junk"] = self.model.junk.items.count
                                self.scaleBrowse(dir)
                            }
                        }
                    }
                    }
                }
            }
        }
    }

    /// At 40,000 files: the range sliders, groups and a file's related ones
    /// (0.1.39), each timed, and the window's longest stall over all of it.
    private func scaleBrowse(_ dir: URL) {
        // One file chosen, as someone browsing would (40,000 selected rows
        // redrawn on every view switch is Select All's cost, checked above);
        // each step is named so a stall says where it was.
        if let first = model.results.first(where: { !$0.isDir }) { model.selectOne(first.path) }
        FreezeWatch.mark("scale ranges")
        let t0 = Date()
        model.histograms = [:] // the ranges step's bars are not these
        model.showRanges = true
        waitFor(30, { self.model.histograms.count == 4 }) { ok in
            self.report["scale_ranges"] = ok
            self.report["scale_ranges_s"] = (Date().timeIntervalSince(t0) * 10).rounded() / 10
            self.model.showRanges = false
            FreezeWatch.mark("scale groups")
            let t1 = Date()
            self.model.viewMode = .groups
            self.waitFor(30, { !self.model.groupsLoading && !self.model.hitGroups.isEmpty }) { _ in
                self.report["scale_groups"] = self.model.hitGroups.count
                self.report["scale_groups_s"] = (Date().timeIntervalSince(t1) * 10).rounded() / 10
                self.model.viewMode = .list
                FreezeWatch.mark("scale related")
                let t2 = Date()
                if let other = self.model.results.dropFirst().first(where: { !$0.isDir }) { self.model.selectOne(other.path) }
                self.waitFor(20, { !self.model.related.isEmpty }) { _ in
                    self.report["scale_related"] = self.model.related.count
                    self.report["scale_related_s"] = (Date().timeIntervalSince(t2) * 10).rounded() / 10
                    let l = FreezeWatch.takeLongest()
                    self.report["scale_longest_stall"] = (l.seconds * 100).rounded() / 100
                    self.report["scale_stall_step"] = l.step
                    self.report["scale_memory_mb"] = Int(FreezeWatch.memoryBytes() >> 20)
                    try? FileManager.default.removeItem(at: dir)
                    self.finish("")
                }
            }
        }
    }

    // MARK: helpers

    private func waitFor(_ seconds: Double, _ ready: @escaping () -> Bool, then: @escaping (Bool) -> Void) {
        let deadline = Date().addingTimeInterval(seconds)
        func check() {
            if ready() { return then(true) }
            if Date() > deadline { return then(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: check)
        }
        check()
    }

    private func after(_ seconds: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: f)
    }

    private func shot(_ name: String) {
        guard let main = NSApp.windows.filter({ $0.isVisible }).max(by: { $0.frame.width < $1.frame.width }) else { return }
        // A sheet open over the window is what there is to see.
        let w = main.attachedSheet ?? main
        // Drawn as it is now, and how many rows its list holds (the checker
        // compares them with what the step found: a picture taken before the
        // window redrew showed 0 files).
        w.contentView?.layoutSubtreeIfNeeded()
        w.displayIfNeeded()
        if let table = Self.firstTable(in: main.contentView) { report["rows_" + name] = table.numberOfRows }
        report["results_" + name] = model.results.count
        // As the window server draws it (the sidebar's and the inspector's
        // translucent materials too); an app may capture its own windows.
        var png: Data?
        if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
            png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        }
        if png == nil, let view = w.contentView?.superview ?? w.contentView,
           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            png = rep.representation(using: .png, properties: [:])
        }
        guard let png else { return }
        try? png.write(to: out.appendingPathComponent(name + ".png"))
        shots.append(name)
    }

    /// The first table in a view's tree (SwiftUI's Table is one).
    static func firstTable(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let t = view as? NSTableView, !t.isHiddenOrHasHiddenAncestor { return t }
        for v in view.subviews { if let t = firstTable(in: v) { return t } }
        return nil
    }

    private var finished = false
    private func finish(_ error: String) {
        guard !finished else { return }
        finished = true
        report["error"] = error
        report["screenshots"] = shots
        report["seconds"] = Int(Date().timeIntervalSince(started))
        report["network_denied"] = model.status?.networkDenied ?? false
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: out.appendingPathComponent("report.json"))
        }
        NSApp.terminate(nil)
    }
}
