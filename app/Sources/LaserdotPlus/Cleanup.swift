import AppKit
import LaserdotKit
import SwiftUI

/// Clean Up (the owner: "clean out junk, remove duplicates to save space"):
/// one screen over the files with three kinds of clean-up for the current
/// place — Duplicates, Junk (system files, unfinished downloads, empty files
/// and folders) and Big & old (large files untouched for years) — each with
/// the space it frees and one Move to Trash (never deletes; Edit ▸ Undo).
/// Rows drawn in a clean-up list (the owner's Junk on an 8 TB drive had tens of
/// thousands; drawing them all froze the window). All are kept, ticked and
/// trashed together; a line says how many more there are.
/// Rows a clean-up table holds (it draws only those on screen; the rest of
/// the finds are counted, ticked and moved with them).
let shownRows = 20_000

/// "and 23,412 more — ticked with the rest" under a long list.
func moreRows(_ total: Int) -> some View {
    Group {
        if total > shownRows {
            Text(String(format: L("cleanup.moreRows"), total - shownRows))
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 4)
        }
    }
}

/// Clean Up's three tabs (0.1.39, the review: seven tabs were three ideas —
/// copies, what takes the space, and files worth a second look).
enum CleanupTab: String, CaseIterable { case duplicates, space, worth }

/// Worth a Look's reasons: one list each, chosen in a row with their counts.
enum WorthReason: String, CaseIterable {
    case junk, bigOld, broken, unwanted, odd

    var title: String {
        switch self {
        case .junk: return L("cleanup.junk")
        case .bigOld: return L("cleanup.bigOld")
        case .broken: return L("broken.short")
        case .unwanted: return L("unwanted.short")
        case .odd: return L("odd.short")
        }
    }

    var symbol: String {
        switch self {
        case .junk: return "trash.slash"
        case .bigOld: return "externaldrive.badge.timemachine"
        case .broken: return "bandage"
        case .unwanted: return "hand.thumbsdown"
        case .odd: return "puzzlepiece"
        }
    }
}

/// Junk: found by the engine walking the place's folders (junk is never
/// indexed, so no search finds it).
final class JunkModel: ObservableObject {
    enum Phase { case idle, scanning, done }
    @Published var phase = Phase.idle
    @Published var items: [JunkItem] = []
    /// A look that could not be finished (the engine did not answer for a
    /// place): said, never shown as "No junk here".
    @Published var failed = false
    /// Files and folders the walk could not read (no permission, a drive that
    /// stopped answering): the list may be incomplete, and says so.
    @Published var unreadable = 0
    /// The place the engine is walking for this look: progress of any other
    /// walk (a place left a moment ago) is not taken.
    private var walking = ""
    @Published var chosen: Set<String> = []
    let engine: Engine
    init(engine: Engine) { self.engine = engine }

    var chosenBytes: UInt64 { items.filter { chosen.contains($0.path) }.reduce(0) { $0 + $1.size } }

    /// While walking: folders gone through and the one it is in.
    @Published var folders: UInt64 = 0
    @Published var current = ""
    private var poll: Timer?
    private var earlier: [JunkItem] = [] // finished roots' finds (several roots)
    private var stopped = false
    /// What the index already knew (shown at once); the walk adds to it.
    private var known: [JunkItem] = []
    /// The running root's finds so far, fetched a piece at a time.
    private var live: [JunkItem] = []

    /// Whether the last look walked every folder (Look Deeper) or only
    /// listed what indexing noted.
    @Published var walked = false
    /// Finds are merged here, off the main thread (a hang report: merging
    /// tens of thousands of finds on the main thread every second).
    private let merge = DispatchQueue(label: "laserdotplus.junk", qos: .userInitiated)

    /// What indexing noted — instant, any drive size (the critique: Junk walked
    /// the whole 8 TB drive each time). `deeper` also walks every folder, for
    /// what indexing has not seen (a drive indexed by an older version).
    func scan(roots: [String], deeper: Bool = false) {
        guard phase != .scanning else { return }
        phase = .scanning
        walked = deeper
        items = []
        chosen = []
        earlier = []
        live = []
        known = []
        stopped = false
        failed = false
        unreadable = 0
        walking = ""
        folders = 0
        current = ""
        let engine = self.engine
        poll?.invalidate()
        if deeper {
            // What is found shows as it is found (the owner: "show results as
            // soon as something is found rather than finish the whole drive").
            poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self, self.phase == .scanning, self.poll != nil, !self.walking.isEmpty else { return }
                let from = self.live.count, walking = self.walking
                DispatchQueue.global(qos: .utility).async {
                    guard let p = engine.junkFound(from: from), p.running, p.root == walking else { return }
                    DispatchQueue.main.async {
                        guard self.phase == .scanning, self.poll != nil, self.walking == walking else { return }
                        if p.from == self.live.count { self.live += p.items } // only what is new
                        if p.total < self.live.count { self.live = [] } // the next root's walk began
                        if !p.items.isEmpty { self.take(self.earlier + self.live) }
                        self.folders = p.folders
                        self.current = p.current
                    }
                }
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // First what the index knows — empty files and folders, old
            // partial downloads, the system files indexing passed — at once.
            var indexed: [JunkItem] = [], failedIndexed = false
            for r in roots {
                do { indexed += try engine.junkIndexed(path: r) } catch { failedIndexed = true }
            }
            DispatchQueue.main.async {
                guard let self, self.phase == .scanning else { return }
                if failedIndexed { self.failed = true }
                self.known = indexed
                self.take([], last: !deeper)
            }
            guard deeper else { return }
            var found: [JunkItem] = []
            for r in roots {
                if DispatchQueue.main.sync(execute: { () -> Bool in
                    guard let self, !self.stopped else { return true }
                    self.walking = r
                    self.live = []
                    return false
                }) { break }
                do { found += try engine.junk(path: r) } catch { DispatchQueue.main.async { self?.failed = true } }
                // What this walk could not read (it is kept once the walk ends).
                let p = engine.junkFound(from: Int.max)
                let missed = (p?.root == r && p?.running == false) ? p?.unreadable ?? 0 : 0
                let sofar = found
                DispatchQueue.main.async { self?.earlier = sofar; self?.live = []; self?.unreadable += missed }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.poll?.invalidate()
                self.poll = nil // a poll still on its way adds nothing now
                self.take(found, last: true)
            }
        }
    }

    /// Show these, ticking new ones (junk: all ticked) and keeping the
    /// user's untickings. Merged and sorted off the main thread, then set once
    /// (ticking tens of thousands of finds one at a time froze the window).
    /// `last`: the look is over once they are shown.
    private func take(_ found: [JunkItem], last: Bool = false) {
        let known = self.known, items = self.items, chosen = self.chosen
        merge.async { [weak self] in
            var seen = Set<String>()
            var all = (known + found).filter { seen.insert($0.path).inserted }
            if last { all.sort { $0.size > $1.size } }
            let shown = Set(items.map(\.path))
            var next = chosen
            for j in all where !shown.contains(j.path) { next.insert(j.path) }
            DispatchQueue.main.async {
                guard let self else { return }
                FreezeWatch.mark("junk finds")
                // The user's tickings and untickings since this merge began stay.
                let untick = chosen.subtracting(self.chosen), tick = self.chosen.subtracting(chosen)
                self.items = all
                self.chosen = next.subtracting(untick).union(tick)
                if last { self.phase = .done }
            }
        }
    }

    func stop() {
        stopped = true
        let engine = self.engine
        DispatchQueue.global(qos: .userInitiated).async { engine.stopJunk() }
    }
}

/// Big & old: from the index (a search), so it is quick on any drive.
final class BigOldModel: ObservableObject {
    enum Phase { case idle, scanning, done }
    @Published var phase = Phase.idle
    @Published var items: [Hit] = []
    @Published var chosen: Set<String> = []
    @Published var minMB = (UserDefaults.standard.object(forKey: "bigOld.minMB") as? Int) ?? 500 {
        didSet { UserDefaults.standard.set(minMB, forKey: "bigOld.minMB") }
    }
    @Published var years = (UserDefaults.standard.object(forKey: "bigOld.years") as? Int) ?? 2 {
        didSet { UserDefaults.standard.set(years, forKey: "bigOld.years") }
    }
    /// Old by: not changed (modified), or not opened (as macOS records it on
    /// the file; a file with no record counts as never opened).
    @Published var byOpened = UserDefaults.standard.bool(forKey: "bigOld.byOpened") {
        didSet { UserDefaults.standard.set(byOpened, forKey: "bigOld.byOpened") }
    }
    /// Last opened, read from the files found (0: never recorded).
    @Published var opened: [String: Int64] = [:]
    /// Matches not looked at (past the engine's last-opened order, or past
    /// what a look takes): said, never dropped silently.
    @Published var notLooked: UInt64 = 0
    /// The most files one look takes.
    static let lookLimit = 100_000
    static let sizes = [100, 500, 1000, 5000]
    static let ages = [1, 2, 5]
    let engine: Engine
    init(engine: Engine) { self.engine = engine }

    var chosenBytes: UInt64 { items.filter { chosen.contains($0.path) }.reduce(0) { $0 + $1.size } }

    func scan(place: String) {
        guard phase != .scanning else { return }
        phase = .scanning
        let size = minMB >= 1000 ? "fsize:>\(minMB / 1000)gb" : "fsize:>\(minMB)mb"
        let age = byOpened ? "" : "before:\(years)y"
        let q = [place, size, age, "-kind:folder"].filter { !$0.isEmpty }.joined(separator: " ")
        let (engine, wantOpened, ageYears) = (self.engine, self.byOpened, self.years)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var hits: [Hit] = []
            var opened: [String: Int64] = [:]
            var notLooked: UInt64 = 0
            let page = 5000
            if wantOpened {
                // Oldest-opened first (the engine reads each file's date), a
                // page at a time, until the files were opened after the
                // cut-off. Past the engine's last-opened order the dates are
                // not known: those files are counted, never taken as unopened.
                let cutoff = Int64(Date().addingTimeInterval(-Double(ageYears) * 365.25 * 86400).timeIntervalSince1970)
                var offset = 0
                while let r = try? engine.byOpened(query: q, offset: offset, limit: page, reverse: true), !r.hits.isEmpty {
                    let ordered = r.orderedUpTo > 0 ? Int(r.orderedUpTo) : Int(r.total)
                    let known = r.hits.prefix(max(0, ordered - offset))
                    hits += known.filter { $0.opened < cutoff }
                    offset += r.hits.count
                    if known.count < r.hits.count || offset >= ordered {
                        notLooked = r.total > UInt64(ordered) ? r.total - UInt64(ordered) : 0
                        break
                    }
                    if let last = known.last, last.opened >= cutoff { break } // the rest were opened since
                }
                for h in hits { opened[h.path] = h.opened }
            } else {
                // Biggest first, every match (up to a look's limit).
                var offset = 0
                while offset < BigOldModel.lookLimit, let r = try? engine.search(query: q, limit: page, offset: offset, sort: .size, reverse: false), !r.hits.isEmpty {
                    hits += r.hits
                    offset += r.hits.count
                    if UInt64(offset) >= r.total { break }
                    if offset >= BigOldModel.lookLimit { notLooked = r.total - UInt64(offset) }
                }
            }
            DispatchQueue.main.async {
                self?.items = hits.sorted { $0.size > $1.size }
                self?.notLooked = notLooked
                self?.opened = opened
                self?.chosen = [] // big files: the user picks
                self?.phase = .done
            }
        }
    }
}

struct CleanupView: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @ObservedObject var junk: JunkModel
    @ObservedObject var big: BigOldModel
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(spacing: 0) {
            // The tabs, and one Done for the whole of Clean Up (0.1.41: each
            // list had its own).
            ZStack {
                Picker("", selection: $model.cleanupTab) {
                    Text(L("cleanup.duplicates")).tag(CleanupTab.duplicates)
                    Text(L("space.title")).tag(CleanupTab.space)
                    Text(L("worth.title")).tag(CleanupTab.worth)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)
                HStack {
                    Spacer()
                    Button(L("review.done")) { model.showDupes = false }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            switch model.cleanupTab {
            case .duplicates: DuplicatesView(model: model, dupes: model.dupes)
            case .space: SpaceView(model: model, space: model.space, root: spaceRoot)
            case .worth:
                WorthBar(model: model, junk: junk, big: big, broken: model.broken, unwanted: model.unwanted, odd: model.odd,
                         lookAll: { model.lookForAll() })
                Divider()
                switch model.worthReason {
                case .junk: junkView
                case .bigOld: bigView
                case .broken:
                    BrokenView(model: model, broken: model.broken, row: { p, s, n, c, t in AnyView(row(path: p, size: s, note: n, chosen: c, isDir: false, toggle: t)) },
                               footer: { c, b, t in AnyView(footer(count: c, bytes: b, trash: t)) })
                case .unwanted:
                    UnwantedView(model: model, unwanted: model.unwanted, row: { p, s, n, c, t in AnyView(row(path: p, size: s, note: n, chosen: c, isDir: false, toggle: t)) },
                                 footer: { c, b, t in AnyView(footer(count: c, bytes: b, trash: t)) })
                case .odd:
                    OddView(model: model, odd: model.odd, footer: { c, b, t in AnyView(footer(count: c, bytes: b, trash: t)) })
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Where Space starts: the drive, or every indexed folder.
    private var spaceRoot: String {
        if case let .drive(name) = model.place, let d = drives.drives.first(where: { $0.name == name }) { return d.mount }
        return ""
    }

    // MARK: Junk

    private var junkView: some View {
        VStack(spacing: 0) {
            ModeHeader(symbol: "trash.slash", title: L("cleanup.junk"), detail: model.placeTitle, done: nil) {
                Button(junk.phase == .idle ? L("cleanup.find") : L("dupes.again")) { model.worthLookedAt = model.place; junk.scan(roots: model.junkRoots) }
                    .disabled(junk.phase == .scanning)
                Button(L("cleanup.junk.deeper")) { model.worthLookedAt = model.place; junk.scan(roots: model.junkRoots, deeper: true) }
                    .help(L("cleanup.junk.deeper.help"))
                    .disabled(junk.phase == .scanning)
            }
            Divider()
            if junk.phase == .done && !junk.walked {
                // Quick look: say what it covered, and how to look further.
                Text(L("cleanup.junk.quick"))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 5)
            }
            if junk.phase == .scanning && junk.walked {
                // How far it has got, what it is reading, and Stop.
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(String(format: L("cleanup.junk.progress"), junk.folders)).monospacedDigit()
                    Text((junk.current as NSString).lastPathComponent).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if !junk.items.isEmpty {
                        Text(String(format: L("dupes.soFar"), countText(junk.items.count, "file"))).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(L("dupes.stop")) { junk.stop() }.help(L("cleanup.junk.stop.help"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.07))
            }
            switch junk.phase {
            case .idle: message("trash.slash", L("cleanup.junk.intro"))
            case .scanning where junk.items.isEmpty: busy(L("cleanup.junk.scanning"))
            case .scanning, .done:
                if junk.items.isEmpty && junk.failed {
                    message("exclamationmark.triangle", L("cleanup.junk.failed"))
                } else if junk.items.isEmpty && junk.unreadable > 0 && junk.phase == .done {
                    message("exclamationmark.triangle", String(format: L("cleanup.junk.incomplete"), countText(junk.unreadable, "item")))
                } else if junk.items.isEmpty {
                    message("checkmark.circle", L("cleanup.junk.none"))
                } else {
                    if junk.failed || junk.unreadable > 0 {
                        // Said even with finds: the list may not be all there is.
                        Label(junk.failed ? L("cleanup.junk.partFailed")
                                          : String(format: L("cleanup.junk.incomplete"), countText(junk.unreadable, "item")),
                              systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                    }
                    CleanupTable(model: model,
                                 rows: junk.items.prefix(shownRows).map { CleanRow(path: $0.path, size: $0.size, note: L("cleanup.why." + $0.why), isDir: $0.why == "empty_folder") },
                                 isChosen: { junk.chosen.contains($0) },
                                 toggle: { p in if junk.chosen.contains(p) { junk.chosen.remove(p) } else { junk.chosen.insert(p) } })
                    moreRows(junk.items.count)
                    footer(count: junk.chosen.count, bytes: junk.chosenBytes, enabled: junk.phase == .done) {
                        // Off the main thread: thousands of files must not freeze the window.
                        // Deepest first: an empty folder inside another moves
                        // before its parent is checked, so the parent is empty
                        // by then and goes in the same clean-up.
                        let paths = junk.chosen.sorted { $0.count > $1.count }
                        // Each checked again right before it moves: a folder
                        // that got files since the look, a file that grew or
                        // was replaced, stays (the look may be minutes old).
                        let why = Dictionary(junk.items.map { ($0.path, $0.why) }, uniquingKeysWith: { a, _ in a })
                        model.trashInBackground(paths, undo: undo, check: { JunkRecheck.stillJunk($0, why: why[$0] ?? "") }) { gone, _ in
                            junk.items.removeAll { gone.contains($0.path) }
                            junk.chosen.subtract(gone)
                        }
                    }
                }
            }
        }
    }

    // MARK: Big & old

    private var bigView: some View {
        VStack(spacing: 0) {
            ModeHeader(symbol: "externaldrive.badge.timemachine", title: L("cleanup.bigOld"), detail: model.placeTitle,
                       done: nil) {
                Picker(L("dupes.larger"), selection: $big.minMB) {
                    ForEach(BigOldModel.sizes, id: \.self) { mb in Text(mb >= 1000 ? "\(mb / 1000) GB" : "\(mb) MB").tag(mb) }
                }
                .fixedSize()
                Picker("", selection: $big.byOpened) {
                    Text(L("cleanup.notChanged")).tag(false)
                    Text(L("cleanup.notOpened")).tag(true)
                }
                .labelsHidden()
                .fixedSize()
                Picker(L("cleanup.for"), selection: $big.years) {
                    ForEach(BigOldModel.ages, id: \.self) { y in Text(String(format: L("cleanup.years"), y)).tag(y) }
                }
                .fixedSize()
                Button(big.phase == .idle ? L("cleanup.find") : L("dupes.again")) { model.worthLookedAt = model.place; big.scan(place: model.dupesScope) }
                    .disabled(big.phase == .scanning)
            }
            Divider()
            switch big.phase {
            case .idle: message("externaldrive.badge.timemachine", L("cleanup.big.intro"))
            case .scanning: busy(L("cleanup.big.scanning"))
            case .done:
                if big.notLooked > 0 {
                    Label(String(format: L("cleanup.big.notLooked"), countText(Int(big.notLooked), "file")), systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
                if big.items.isEmpty {
                    message("checkmark.circle", L("cleanup.big.none"))
                } else {
                    CleanupTable(model: model,
                                 rows: big.items.prefix(shownRows).map { h in
                                     CleanRow(path: h.path, size: h.size, note: big.byOpened
                                         ? (big.opened[h.path].flatMap { $0 > 0 ? String(format: L("bar.opened"), dateText($0)) : nil } ?? L("cleanup.neverOpened"))
                                         : String(format: L("bar.modified"), dateText(h.modified)), isDir: false)
                                 },
                                 isChosen: { big.chosen.contains($0) },
                                 toggle: { p in if big.chosen.contains(p) { big.chosen.remove(p) } else { big.chosen.insert(p) } })
                    moreRows(big.items.count)
                    footer(count: big.chosen.count, bytes: big.chosenBytes) {
                        // Off the main thread: thousands of files must not freeze the window.
                        let paths = Array(big.chosen)
                        model.trashInBackground(paths, undo: undo) { gone, _ in
                            big.items.removeAll { gone.contains($0.path) }
                            big.chosen.subtract(gone)
                        }
                    }
                }
            }
        }
    }

    // MARK: pieces

    private func row(path: String, size: UInt64, note: String, chosen: Bool, isDir: Bool, toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: chosen ? "checkmark.square.fill" : "square")
                .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle) // the box ticks; the row shows the file
            FileIcon(path: path, size: 24, thumbnail: !isDir)
            VStack(alignment: .leading, spacing: 1) {
                Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(whereText(path)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(note).font(.caption).foregroundStyle(.secondary)
            Text(isDir ? "" : bytesText(size)).font(.caption).monospacedDigit().frame(width: 70, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.inspect(path, size: size) }
        .background(model.selection == [path] ? Color.accentColor.opacity(0.15) : Color.clear)
        .contextMenu {
            Button(L("action.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
        }
    }

    /// `enabled` false while a walk still runs (Stop ends it at once).
    private func footer(count: Int, bytes: UInt64, enabled: Bool = true, trash: @escaping () -> Void) -> some View {
        HStack {
            Text(count == 0 ? L("cleanup.noneChosen") : String(format: L("cleanup.chosen"), countText(count, "file"), bytesText(bytes)))
                .foregroundStyle(.secondary)
            Spacer()
            // Nothing chosen: a plain "Move to Trash", not "Move 0 files (Zero KB)".
            Button(count == 0 ? L("dupes.trash") : String(format: L("cleanup.trash"), countText(count, "file"), bytesText(bytes))) {
                let a = NSAlert()
                a.messageText = String(format: L("cleanup.confirm"), countText(count, "file"), bytesText(bytes))
                a.informativeText = L("dupes.confirm.help")
                a.addButton(withTitle: L("dupes.trash"))
                a.addButton(withTitle: L("action.cancel"))
                if a.runFront() == .alertFirstButtonReturn { trash() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(count == 0 || !enabled)
        }
        .padding(10)
    }

    /// macOS's own empty-state look (symbol, then the words).
    private func message(_ symbol: String, _ text: String) -> some View {
        ContentUnavailableView {
            Image(systemName: symbol)
        } description: {
            Text(text)
        }
    }

    private func busy(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Worth a Look's reasons, each with what it found (count and size) once
/// looked for; Look at All looks for every one.
struct WorthBar: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var junk: JunkModel
    @ObservedObject var big: BigOldModel
    @ObservedObject var broken: BrokenModel
    @ObservedObject var unwanted: UnwantedModel
    @ObservedObject var odd: OddModel
    let lookAll: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(WorthReason.allCases, id: \.self) { r in
                    let chosen = model.worthReason == r
                    Button { model.worthReason = r } label: {
                        HStack(spacing: 4) {
                            Image(systemName: r.symbol)
                            Text(r.title)
                            if let f = found(r) {
                                Text(f.count == 0 ? "0" : "\(f.count) · \(bytesText(f.bytes))")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else if busy(r) {
                                ProgressView().controlSize(.mini)
                            }
                        }
                        .fixedSize()
                    }
                    .buttonStyle(.bordered)
                    .tint(chosen ? Color.accentColor : nil)
                    .background(chosen ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .fixedSize()
                }
            }
            Button(L("worth.all"), action: lookAll)
                .help(L("worth.all.help"))
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func found(_ r: WorthReason) -> (count: Int, bytes: UInt64)? { r.found(in: model) }
    private func busy(_ r: WorthReason) -> Bool { r.busy(in: model) }
}

extension WorthReason {
    /// What this reason found, once its look is over (nil before).
    func found(in m: LibraryModel) -> (count: Int, bytes: UInt64)? {
        switch self {
        case .junk: return m.junk.phase == .done ? (m.junk.items.count, m.junk.items.reduce(UInt64(0)) { $0 + $1.size }) : nil
        case .bigOld: return m.bigOld.phase == .done ? (m.bigOld.items.count, m.bigOld.items.reduce(UInt64(0)) { $0 + $1.size }) : nil
        case .broken: return m.broken.phase == .done ? (m.broken.items.count, m.broken.items.reduce(UInt64(0)) { $0 + $1.size }) : nil
        case .unwanted: return m.unwanted.phase == .done ? (m.unwanted.items.count, m.unwanted.items.reduce(UInt64(0)) { $0 + $1.hit.size }) : nil
        case .odd: return m.odd.phase == .done ? (m.odd.items.count, m.odd.items.reduce(UInt64(0)) { $0 + $1.hit.size }) : nil
        }
    }

    func busy(in m: LibraryModel) -> Bool {
        switch self {
        case .junk: return m.junk.phase == .scanning
        case .bigOld: return m.bigOld.phase == .scanning
        case .broken: return m.broken.phase == .scanning
        case .unwanted: return m.unwanted.phase == .scanning
        case .odd: return m.odd.phase == .scanning
        }
    }
}


/// Junk checked again on the disk right before it moves to the Trash.
enum JunkRecheck {
    /// The engine's system files (scan.SystemJunkNames, "._…"), minus those
    /// that carry something the user sees (a folder's icon, its local name).
    private static let system: Set<String> = [".ds_store", ".apdisk", ".com.apple.timemachine.donotpresent",
                                              "thumbs.db", "ehthumbs.db", "desktop.ini", ".directory"]

    static func isSystemFile(_ name: String) -> Bool {
        (name.hasPrefix("._") && name.count > 2) || system.contains(name.lowercased())
    }

    static func stillJunk(_ path: String, why: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        let kind = st.st_mode & 0o170000
        switch why {
        case "empty_folder":
            guard kind == 0o040000,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
            // Only system files, and plain files at that (a folder named
            // .DS_Store may hold anything).
            return names.allSatisfy { name in
                var e = stat()
                return isSystemFile(name) && lstat(path + "/" + name, &e) == 0 && (e.st_mode & 0o170000) == 0o100000
            }
        case "empty_file":
            return kind == 0o100000 && st.st_size == 0
        case "system":
            return kind == 0o100000
        case "partial":
            // Still untouched for a day: a download that went on since the
            // look (or is going on now) stays.
            return kind == 0o100000 && Double(st.st_mtimespec.tv_sec) < Date().timeIntervalSince1970 - 86_400
        default:
            return false
        }
    }
}
