import AppKit
import LaserdotKit
import SwiftUI

enum ViewMode: String, CaseIterable { case list, grid, sheet, groups }

/// Where the window looks: everything plugged in, this Mac, or one drive.
enum Place: Hashable {
    case everywhere, thisMac, drive(String)

    /// The search word for it (`volume:`), the drive's name folded as the
    /// engine folds names.
    var token: String? {
        switch self {
        case .everywhere: return nil
        case .thisMac: return "volume:local"
        case let .drive(name):
            let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            return "volume:\"" + folded.replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
    }
}

/// The window's state: what is searched, the filters ticked, the results,
/// the selection and its details. Privacy: nothing here is written to disk
/// except the view mode, sort and tile size (no names, no searches).
final class LibraryModel: ObservableObject {
    let engine: Engine

    @Published var text = "" { didSet { if text != oldValue { activeView = nil; looks = nil; schedule(); suggestSoon() } } }
    /// Ways out of a search that found nothing ("Without kind:video: 3").
    @Published private(set) var ways: [Wire.Relax] = []
    /// Suggestions for the word being typed, with counts.
    @Published private(set) var suggestions: [Wire.Suggestion] = []
    /// The suggestion picked with ↓/↑ (Return takes it); nil: none.
    @Published var suggestionPick: Int?
    /// Compare Places is open.
    @Published var showCompare = false
    private var suggestGen = 0
    private let helpQueue = DispatchQueue(label: "laserdot.searchhelp", qos: .userInitiated)
    /// The saved view now shown (highlighted in the sidebar) until the words
    /// or choices change.
    @Published var activeView: String?
    /// The Find Duplicates panel is open over the files.
    @Published var showDupes = false
    lazy var dupes = DupesModel(engine: engine)
    lazy var junk = JunkModel(engine: engine)
    lazy var bigOld = BigOldModel(engine: engine)
    lazy var space = SpaceModel(engine: engine)
    lazy var broken = BrokenModel(engine: engine)
    lazy var unwanted = UnwantedModel(engine: engine)
    lazy var odd = OddModel(engine: engine)
    let views = SavedViews()
    /// Which clean-up the Clean Up screen shows.
    @Published var cleanupTab = CleanupTab.duplicates

    /// Open the Clean Up screen on one of its tabs.
    func openCleanup(_ tab: CleanupTab) {
        cleanupTab = tab
        showDupes = true
    }

    /// The place, in words (the duplicates panel's title).
    var placeTitle: String {
        switch place {
        case .everywhere: return L("place.everywhere")
        case .thisMac: return L("place.thisMac")
        case let .drive(name): return name
        }
    }

    /// Where duplicates are looked for: the current place.
    var dupesScope: String { place.token ?? "" }

    /// Remembered between launches only when it is Everything or This Mac: a
    /// drive's name is not kept on this Mac (privacy).
    @Published var place: Place = UserDefaults.standard.string(forKey: "place") == "thisMac" ? .thisMac : .everywhere {
        didSet {
            if place != oldValue { filters = [:]; activeView = nil; looks = nil; schedule(now: true) }
            switch place {
            case .thisMac: UserDefaults.standard.set("thisMac", forKey: "place")
            default: UserDefaults.standard.set("everywhere", forKey: "place")
            }
        }
    }
    /// The inspector (the file's preview and details) is shown; remembered.
    /// Last opened, by path, as read (kept for the session; never written).
    var openedCache: [String: Int64] = [:]
    @Published var showInspector = (UserDefaults.standard.object(forKey: "showInspector") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(showInspector, forKey: "showInspector") }
    }
    /// Chosen filter values, by group (several in a group: any of them).
    @Published private(set) var filters: [String: [String]] = [:]
    /// Values left out (⌥-click): each is a "-" word.
    @Published private(set) var excluded: [String] = []
    /// How each chosen value reads, for its pill.
    private var labels: [String: String] = [:]
    /// More choices: every value of every group (remembered).
    @Published var allChoices = UserDefaults.standard.bool(forKey: "allChoices") {
        didSet { UserDefaults.standard.set(allChoices, forKey: "allChoices") }
    }
    @Published var sort: SortKey = SortKey(rawValue: UserDefaults.standard.string(forKey: "sort") ?? "") ?? .modified {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "sort"); if sort != oldValue { openedOrder = nil; schedule(now: true) } }
    }
    @Published var reverse = UserDefaults.standard.object(forKey: "reverse") as? Bool ?? true {
        didSet { UserDefaults.standard.set(reverse, forKey: "reverse"); if reverse != oldValue { schedule(now: true) } }
    }
    // The timeline (0.1.36 and before) became Groups, by month among others.
    @Published var viewMode = ViewMode(rawValue: UserDefaults.standard.string(forKey: "viewMode").map { $0 == "timeline" ? "groups" : $0 } ?? "") ?? .list {
        didSet {
            UserDefaults.standard.set(viewMode.rawValue, forKey: "viewMode")
            if viewMode == .groups, oldValue != .groups { loadHitGroups() }
        }
    }
    /// Groups: what the files are grouped by (year, month, folder, kind, res,
    /// artist…). Kept for this run only.
    @Published var groupBy = "month" { didSet { if groupBy != oldValue { closedGroups = []; loadHitGroups() } } }
    @Published private(set) var hitGroups: [HitGroup] = []
    @Published private(set) var groupsLoading = false
    /// Headings folded away (by their id).
    @Published var closedGroups: Set<String> = []
    private var hitGroupsGen = 0
    /// The selected folder's summary; the selected file's related files.
    @Published private(set) var folderSummary: FolderSummary?
    @Published private(set) var related: [TaggedHit] = []
    /// Looks Like This: the pictures shown instead of a search's results.
    struct LooksState {
        let path: String
        let name: String
        var result: LooksResult?
        var running = true
        var problem: String?
    }
    @Published private(set) var looks: LooksState?
    /// Range sliders (0.1.38): shown or not (not remembered), and each
    /// measure's bars for the search without its own range.
    @Published var showRanges = false { didSet { if showRanges && !oldValue { loadHistograms() } } }
    @Published var histograms: [String: Histogram] = [:]
    var histogramsGen = 0
    let rangesQueue = DispatchQueue(label: "laserdot.ranges", qos: .userInitiated)
    /// What These Have in Common: the facts the selected files share.
    struct CommonState {
        let files: Int
        var facts: [SharedFact] = []
        var chosen: Set<String> = []
        var count: UInt64?
        var loading = true
        var problem: String?
    }
    @Published var common: CommonState?
    var commonGen = 0
    /// A file to select once the search shows it (a related file followed).
    private var pendingSelect: String?
    let browseQueue = DispatchQueue(label: "laserdot.browse", qos: .userInitiated)
    private let infoQueue = DispatchQueue(label: "laserdot.info", qos: .userInitiated)
    @Published var tileSize: Double = UserDefaults.standard.object(forKey: "tileSize") as? Double ?? 160 {
        didSet { UserDefaults.standard.set(tileSize, forKey: "tileSize") }
    }

    @Published private(set) var results: [Hit] = []
    @Published private(set) var total: UInt64 = 0
    @Published private(set) var groups: [RefineGroup] = []
    @Published private(set) var searching = false
    @Published private(set) var problem: String?
    @Published var selection: Set<String> = [] {
        didSet {
            guard selection != oldValue else { return }
            if selection.count < oldValue.count, oldValue.count > 1 { Self.noteShrink(oldValue.count, selection.count) }
            selectionChanged()
        }
    }

    /// What shrank a selection of several files lately: the counts and the
    /// app's own steps that did it — never a file's name — for Help ▸ Report a
    /// Problem (the owner's ⌘-click selections vanished; this says why).
    static var selectionTrace: [String] = []
    private static func noteShrink(_ from: Int, _ to: Int) {
        let steps = Thread.callStackSymbols.dropFirst(2)
            .filter { $0.contains("LaserdotPlus") && !$0.contains("selection") }
            .prefix(4)
            .compactMap { line -> String? in
                // "3 LaserdotPlus 0x… $s12LaserdotPlus…mangled + 12": the symbol only.
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                return parts.count > 3 ? String(parts[3]) : nil
            }
        selectionTrace.append("\(from)→\(to): " + steps.joined(separator: " < "))
        if selectionTrace.count > 8 { selectionTrace.removeFirst(selectionTrace.count - 8) }
    }
    @Published private(set) var details: FileDetails?
    @Published private(set) var status: DaemonStatus?
    /// Something the window should say for a moment ("Moved 3 items to the Trash").
    /// A short message in the bottom bar; it goes by itself after a while.
    @Published var notice: String? {
        didSet {
            guard let n = notice, n != L("notice.selectingAll") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                if self?.notice == n { self?.notice = nil }
            }
        }
    }
    /// Something went wrong (files that could not be moved, a rename that
    /// failed): stays until dismissed, unlike `notice`, which fades (the
    /// critique: "3 could not be moved" vanished after 8 seconds).
    @Published var trouble: String?
    /// Bumped by Edit ▸ Find (⌘F): the search box takes the keyboard.
    @Published var focusSearch = 0
    /// The clean-up tray: files marked (in review mode, or from a menu) to
    /// go to the Trash or to a folder; nothing moves until it is applied.
    @Published private(set) var tray: [String: TrayItem] = [:]
    /// Review mode: the result shown full-window (nil: not reviewing).
    @Published var reviewIndex: Int? { didSet { if reviewIndex == nil { sweep = nil } } }
    /// The "What is this?" sweep: review mode over only the files whose
    /// names say nothing (nil: review goes through every result).
    @Published var sweep: [Hit]?
    /// What review mode walks through.
    var reviewItems: [Hit] { sweep ?? results }

    static let page = 500
    private var generation = 0
    private var pending: DispatchWorkItem?
    private let searchQueue = DispatchQueue(label: "laserdotplus.search", qos: .userInitiated)
    private let refineQueue = DispatchQueue(label: "laserdotplus.refine", qos: .userInitiated)
    private let detailsQueue = DispatchQueue(label: "laserdotplus.details", qos: .userInitiated)
    private var statusTimer: Timer?
    private var goneTimer: Timer?
    private var checkingGone = false

    /// Files deleted or moved away in Finder leave the list even when the
    /// drive's file events never arrive (exFAT drives, like the owner's T5
    /// EVO, can lose them): every few seconds the top of the list is checked
    /// off the main thread; what is gone is dropped at once, and the engine
    /// is asked to list those folders again.
    func dropGone(all: Bool = false, done: (() -> Void)? = nil) {
        guard !checkingGone, !results.isEmpty else { done?(); return }
        checkingGone = true
        let paths = (all ? results.prefix(20_000) : results.prefix(1500)).map(\.path)
        let engine = self.engine
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let gone = Set(paths.filter { !FileManager.default.fileExists(atPath: $0) })
            if !gone.isEmpty {
                Set(gone.map { ($0 as NSString).deletingLastPathComponent }).forEach { engine.touched(folder: $0) }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.checkingGone = false
                defer { done?() }
                guard !gone.isEmpty else { return }
                let before = self.results.count
                self.results.removeAll { gone.contains($0.path) }
                self.total -= UInt64(min(Int(self.total), before - self.results.count))
                self.selection.subtract(gone)
                self.noteGone(gone)
                self.schedule(now: true, keepSelection: true)
            }
        }
    }

    /// Files that left the list (trashed, moved, found gone) — kept out of
    /// new results until the engine has caught up (the owner: "when a few
    /// deletes are made, it is not being reflected": a refresh while the engine
    /// was busy indexing brought them back). One that is back on disk (undo)
    /// shows again.
    private var goneLately: [String: Date] = [:]

    func noteGone(_ paths: Set<String>) {
        let now = Date()
        for p in paths { goneLately[p] = now }
        // Forgotten after 15 minutes: the engine has long caught up by then.
        goneLately = goneLately.filter { now.timeIntervalSince($0.value) < 900 }
    }

    /// The hits without files that went away (checked on disk only for
    /// those, a handful).
    private func withoutGone(_ hits: [Hit]) -> (hits: [Hit], dropped: Int) {
        guard !goneLately.isEmpty else { return (hits, 0) }
        let kept = hits.filter { h in goneLately[h.path] == nil || FileManager.default.fileExists(atPath: h.path) }
        return (kept, hits.count - kept.count)
    }

    /// View ▸ Refresh (⌥⌘R): every loaded row is checked on disk, what is
    /// gone leaves at once, the engine lists those folders again, and the
    /// search runs again.
    @Published private(set) var refreshing = false
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        dropGone(all: true) { [weak self] in
            guard let self else { return }
            self.refreshing = false
            self.schedule(now: true, keepSelection: true)
            self.loadGroups(self.effectiveQuery, gen: self.generation)
        }
    }

    init(engine: Engine) {
        self.engine = engine
    }

    // MARK: lifecycle

    func start() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let st = (try? self.engine.connect()) ?? self.engine.status()
            DispatchQueue.main.async {
                self.status = st
                self.indexThisMacOnce(st)
                self.schedule(now: true)
            }
        }
        statusTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refreshStatus() }
        watchChanges()
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            LibraryModel.lastInput = Date()
            // Word completion in the search box: Tab and → fill in the
            // suggestion (a text field takes these keys before SwiftUI sees
            // them, so they are caught here).
            if e.type == .keyDown, let self, self.searchFocused,
               e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               self.searchKey(e.keyCode, caretAtEnd: Self.caretAtEnd()) {
                return nil
            }
            return e
        }
        goneTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.dropGone() }
    }

    /// This Mac's home folder is indexed on first use (its index stays on
    /// this Mac's own disk).
    private func indexThisMacOnce(_ st: DaemonStatus) {
        guard st.running, st.folders.isEmpty, !SelfTest.active else { return }
        index(folder: NSHomeDirectory())
    }

    /// One status request at a time: if the engine is slow to answer, the
    /// timer does not pile up waiting threads (they starved the app until
    /// the window froze).
    private var statusInFlight = false
    private var lastAutoRefresh = Date.distantPast
    /// The index changed and the list has not been refreshed for it yet.
    private var pendingChange = false

    /// The engine says when the index changes (the critique: asking every 3 s
    /// kept a busy drive busier); one request waits for it.
    private func watchChanges() {
        let engine = self.engine
        Thread.detachNewThread { [weak self] in
            var since = engine.waitChange(since: UInt64.max) ?? 0
            while self != nil {
                guard let n = engine.waitChange(since: since) else { Thread.sleep(forTimeInterval: 3); continue }
                if n != since {
                    since = n
                    DispatchQueue.main.async { self?.pendingChange = true; self?.refreshIfDue() }
                }
            }
        }
    }

    /// Refresh the list for index changes — at most every 15 s while indexing
    /// (2 s otherwise), and never while you scroll or click (the owner: a
    /// beachball every 5 s on a new 8 TB drive, and the list would not scroll).
    /// Also tried on each status tick, so a deferred change is not lost.
    private func refreshIfDue() {
        guard pendingChange else { return }
        let busy = status?.indexing != nil
        let quiet = Date().timeIntervalSince(Self.lastInput) > 4
        let due = Date().timeIntervalSince(lastAutoRefresh) > (busy ? 15 : 2)
        guard quiet, due else { return }
        pendingChange = false
        lastAutoRefresh = Date()
        schedule(now: true, keepSelection: true)
    }
    /// When you last scrolled, clicked or typed (a refresh waits for a pause).
    static var lastInput = Date.distantPast
    private var inputMonitor: Any?
    func refreshStatus() {
        guard !statusInFlight else { return }
        statusInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let st = self.engine.status()
            DispatchQueue.main.async {
                self.statusInFlight = false
                let wasIndexing = self.status?.indexing != nil
                if let p = st.indexing {
                    if self.indexStart?.root != p.root { self.indexStart = (p.root, Date(), p.done) }
                } else {
                    self.indexStart = nil
                }
                let changed = st.changes != (self.status?.changes ?? st.changes)
                self.status = st
                // Results follow the index: a file deleted or moved away in
                // Finder leaves the list within a few seconds, one added
                // appears (the selection is kept where it still exists).
                _ = changed // index changes come from watchChanges now
                if wasIndexing && st.indexing == nil { self.pendingChange = true }
                self.refreshIfDue()
            }
        }
    }

    /// Where an indexing run started (root, time, files done), for its time left.
    private var indexStart: (root: String, at: Date, done: UInt64)?

    /// "Indexing Home · 40% · about 3 min left" (the owner: waiting was opaque).
    var indexingText: String? {
        guard let p = status?.indexing else { return nil }
        let name = (p.root as NSString).lastPathComponent
        guard p.total > 0, p.done <= p.total else { return String(format: L("status.indexing"), name) }
        let pct = Int(Double(p.done) * 100 / Double(p.total))
        var text = String(format: L("status.indexingPct"), name, pct)
        if let s = indexStart, s.root == p.root, p.done > s.done {
            let rate = Double(p.done - s.done) / max(1, Date().timeIntervalSince(s.at))
            let left = Double(p.total - p.done) / max(rate, 0.001)
            if left.isFinite, left > 5 { text += " · " + String(format: L("status.left"), durationText(left)) }
        }
        return text
    }

    func drivesChanged() { schedule(now: true, keepSelection: true) }

    func index(folder: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = try? self?.engine.index(path: folder)
            DispatchQueue.main.async { self?.schedule(now: true, keepSelection: true) }
        }
    }

    func chooseFolderToIndex() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L("menu.indexFolder.prompt")
        if panel.runFront() == .OK, let url = panel.url { index(folder: url.path) }
    }

    // MARK: the search

    /// What is sent: the words typed, the place, then each group's ticked
    /// values (any of them: OR binds tighter than the space). With nothing
    /// typed or ticked: every file.
    var effectiveQuery: String { effectiveQuery(without: nil) }

    /// The search without one group's choice (a range slider's bars are
    /// counted without its own range, so it can be dragged again).
    func effectiveQuery(without skip: String?) -> String {
        var parts: [String] = []
        let typed = text.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { parts.append(typed) }
        if let t = place.token { parts.append(t) }
        for g in groups.map(\.id) + filters.keys.filter({ id in !groups.contains { $0.id == id } }).sorted() {
            if g != skip, let toks = filters[g], !toks.isEmpty { parts.append(toks.joined(separator: " OR ")) }
        }
        parts += excluded.map { "-" + $0 }
        if typed.isEmpty { parts.append("-kind:folder") }
        return parts.joined(separator: " ")
    }

    func isOn(_ group: String, _ token: String) -> Bool { filters[group]?.contains(token) ?? false }

    func toggle(_ group: String, _ token: String, label: String? = nil) {
        activeView = nil
        if let label { labels[token] = label }
        var toks = filters[group] ?? []
        if let i = toks.firstIndex(of: token) { toks.remove(at: i) } else { toks.append(token) }
        filters[group] = toks.isEmpty ? nil : toks
        schedule(now: true)
    }

    /// A range slider's bars chosen: one choice per measure, a pill like the
    /// others ("Size 100 MB–1 GB"); nil clears it.
    func setRange(_ field: String, token: String?, label: String) {
        activeView = nil
        if let token {
            labels[token] = label
            filters["range." + field] = [token]
        } else {
            filters["range." + field] = nil
        }
        schedule(now: true)
    }

    func rangeToken(_ field: String) -> String? { filters["range." + field]?.first }

    func exclude(_ group: String, _ token: String, label: String) {
        activeView = nil
        labels[token] = label
        if var toks = filters[group], let i = toks.firstIndex(of: token) {
            toks.remove(at: i)
            filters[group] = toks.isEmpty ? nil : toks
        }
        if !excluded.contains(token) { excluded.append(token) }
        schedule(now: true)
    }

    var filtersForSaving: [String: [String]] { filters }
    var excludedForSaving: [String] { excluded }
    var labelsForSaving: [String: String] { labels }

    /// A saved view: its words and choices, in the current place.
    func apply(_ v: SavedView) {
        labels.merge(v.labels) { $1 }
        filters = v.filters
        excluded = v.excluded
        text = v.text
        closeSuggestions()
        schedule(now: true)
        activeView = v.name
    }

    func clearFilters() {
        activeView = nil
        filters = [:]
        excluded = []
        place = .everywhere
        schedule(now: true)
    }

    var hasFilters: Bool { !filters.isEmpty || !excluded.isEmpty || place != .everywhere }

    struct Pill {
        let group: String?; let token: String; let label: String; let excluded: Bool
        var isPlace = false
    }

    /// The chosen place (a drive or This Mac — the owner: "when i choose a
    /// disk, it should be included and shown in the search bar"), then the
    /// chosen and left-out values, as pills in the search box.
    var pills: [Pill] {
        var out: [Pill] = []
        switch place {
        case .everywhere: break
        case .thisMac: out.append(Pill(group: nil, token: place.token ?? "", label: L("place.thisMac"), excluded: false, isPlace: true))
        case let .drive(name): out.append(Pill(group: nil, token: place.token ?? name, label: name, excluded: false, isPlace: true))
        }
        let chosen = filters.keys.sorted().flatMap { g in (filters[g] ?? []).map { Pill(group: g, token: $0, label: labels[$0] ?? $0, excluded: false) } }
        return out + chosen + excluded.map { Pill(group: nil, token: $0, label: labels[$0] ?? $0, excluded: true) }
    }

    func removePill(_ p: Pill) {
        if p.isPlace {
            place = .everywhere
        } else if p.excluded {
            excluded.removeAll { $0 == p.token }
            schedule(now: true)
        } else if let g = p.group {
            toggle(g, p.token)
        }
    }

    // MARK: help while searching

    /// Nothing found: ask which part to drop (never the hidden -kind:folder).
    private func loadWays(_ q: String, found: UInt64, gen: Int) {
        guard found == 0 else { ways = []; return }
        let engine = self.engine
        helpQueue.async { [weak self] in
            let w = engine.relax(query: q, keep: ["-kind:folder"])
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                self.ways = w
            }
        }
    }

    /// Take a way out: drop that part, wherever it came from (the place, a
    /// choice, a left-out value or the words typed).
    func take(_ w: Wire.Relax) {
        ways = []
        if let t = place.token, w.removed == t {
            place = .everywhere
            return
        }
        if w.removed.hasPrefix("-"), excluded.contains(String(w.removed.dropFirst())) {
            excluded.removeAll { $0 == String(w.removed.dropFirst()) }
            schedule(now: true)
            return
        }
        if let g = filters.first(where: { $0.value.joined(separator: " OR ") == w.removed })?.key {
            activeView = nil
            filters[g] = nil
            schedule(now: true)
            return
        }
        if let r = text.range(of: w.removed) {
            var t = text
            t.removeSubrange(r)
            text = t.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            closeSuggestions()
        }
    }

    /// Files like this one (same kind and length, same day, similar size):
    /// its search goes in the box, the choices cleared, the place kept.
    func findSimilar(_ h: Hit) {
        let engine = self.engine
        helpQueue.async { [weak self] in
            let q = engine.similar(path: h.path)
            DispatchQueue.main.async {
                guard let self else { return }
                guard let q, !q.isEmpty else { NSSound.beep(); return }
                self.activeView = nil
                self.filters = [:]
                self.excluded = []
                self.text = q
                self.closeSuggestions()
                self.schedule(now: true)
            }
        }
    }

    /// Ask for suggestions for the last word typed, shortly after typing stops.
    private func suggestSoon() {
        suggestGen += 1
        let gen = suggestGen
        let (q, place, engine) = (text, self.place.token ?? "", self.engine)
        suggestionPick = nil
        if q.isEmpty || q.hasSuffix(" ") {
            suggestions = []
            return
        }
        helpQueue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            var stale = false
            DispatchQueue.main.sync { stale = gen != self.suggestGen }
            if stale { return }
            let s = engine.suggestions(query: q, cursor: q.unicodeScalars.count, place: place)
            DispatchQueue.main.async {
                guard gen == self.suggestGen else { return }
                self.suggestions = s
            }
        }
    }

    /// Put a suggestion in the box, in place of the word it was for.
    func pick(_ s: Wire.Suggestion) {
        let scalars = Array(text.unicodeScalars)
        let lo = max(0, min(s.start, scalars.count)), hi = max(lo, min(s.end, scalars.count))
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars[..<lo])
        out.append(contentsOf: (s.insert + " ").unicodeScalars)
        out.append(contentsOf: scalars[hi...])
        text = String(out)
        // The word is done: no suggestions until the next one.
        suggestGen += 1
        suggestions = []
        suggestionPick = nil
    }

    /// The search box has the keyboard (set by the box).
    var searchFocused = false

    /// The rest of the word the suggestion would complete, shown in grey after
    /// what is typed ("kind:vi" → "deo"); nil when it does not continue the
    /// word (a detail such as artist:fairouz for "fair" is in the row only).
    var completion: (suggestion: Wire.Suggestion, rest: String)? {
        let at = suggestionPick ?? 0
        guard suggestions.indices.contains(at) else { return nil }
        let s = suggestions[at]
        let typed = Array(text.unicodeScalars)
        guard s.end == typed.count, s.start >= 0, s.start <= s.end else { return nil }
        let word = String(String.UnicodeScalarView(typed[s.start ..< s.end]))
        let insert = s.insert
        guard insert.count > word.count, insert.lowercased().hasPrefix(word.lowercased()) else { return nil }
        let rest = String(String.UnicodeScalarView(insert.unicodeScalars.dropFirst(word.unicodeScalars.count)))
        return rest.isEmpty ? nil : (s, rest)
    }

    /// A key in the search box while suggestions show: Tab fills in the
    /// picked (else the first) suggestion, → the grey completion (only with
    /// the caret at the end), ↓/↑ pick, Return takes the picked one, Esc
    /// hides them. True when the key was used.
    func searchKey(_ code: UInt16, caretAtEnd: Bool) -> Bool {
        guard !suggestions.isEmpty else { return false }
        switch code {
        case 48: // Tab
            pick(suggestions[suggestionPick ?? 0])
        case 124: // →
            guard caretAtEnd, let c = completion else { return false }
            pick(c.suggestion)
        case 125: // ↓
            suggestionPick = min((suggestionPick ?? -1) + 1, suggestions.count - 1)
        case 126: // ↑
            guard let i = suggestionPick else { return false }
            suggestionPick = i > 0 ? i - 1 : nil
        case 36, 76: // Return, Enter
            guard let i = suggestionPick, suggestions.indices.contains(i) else { return false }
            pick(suggestions[i])
        case 53: // Esc
            closeSuggestions()
        default:
            return false
        }
        return true
    }

    /// The caret is at the end of the text being edited, nothing selected.
    static func caretAtEnd() -> Bool {
        guard let tv = NSApp.keyWindow?.firstResponder as? NSTextView else { return true }
        let r = tv.selectedRange()
        return r.length == 0 && r.location == (tv.string as NSString).length
    }

    func closeSuggestions() {
        suggestGen += 1
        suggestions = []
        suggestionPick = nil
    }

    /// The choices still open: chosen values are pills, not chips.
    var openGroups: [RefineGroup] {
        let on = Set(filters.values.flatMap { $0 } + excluded)
        return groups.compactMap { g in
            let opts = g.options.filter { !on.contains($0.token) && !$0.isSelected && !$0.isExcluded }
            return opts.isEmpty ? nil : RefineGroup(id: g.id, family: g.family, options: opts)
        }
    }

    // MARK: select all

    /// Every file in the current place and search — with a drive chosen,
    /// the whole drive (the owner: "a way to select the whole drive"): the
    /// rest is loaded first (up to 200,000 files).
    func selectAll() {
        guard canLoadMore else {
            selection = Set(results.map(\.path))
            return
        }
        let gen = generation
        let q = effectiveQuery
        let (sort, reverse, engine, start, total) = (self.sort, self.reverse, self.engine, results.count, self.total)
        notice = L("notice.selectingAll")
        searchQueue.async { [weak self] in
            var more: [Hit] = []
            var offset = start
            while UInt64(offset) < total, offset < 200_000,
                  let r = try? engine.search(query: q, limit: 5000, offset: offset, sort: sort, reverse: reverse), !r.hits.isEmpty {
                more += r.hits
                offset += r.hits.count
            }
            DispatchQueue.main.async {
                // Still the same search (a refresh in between must not undo
                // Select All — the 40,000-file self-test caught it).
                guard let self, q == self.effectiveQuery else { return }
                _ = gen
                let have = Set(self.results.map(\.path))
                self.results += more.filter { !have.contains($0.path) }
                self.selection = Set(self.results.map(\.path))
                self.notice = nil
            }
        }
    }

    /// Searches shortly after typing stops (at once for clicks).
    func schedule(now: Bool = false, keepSelection: Bool = false) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runSearch(keepSelection: keepSelection) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 0 : 0.18), execute: work)
    }

    private func runSearch(keepSelection: Bool) {
        // Looks Like This shows its own pictures until it is closed.
        if looks != nil {
            searching = false
            return
        }
        generation += 1
        let gen = generation
        let q = effectiveQuery
        let (sort, reverse, engine, opened) = (self.sort, self.reverse, self.engine, self.openedOrder)
        // A refresh brings back as many rows as were loaded (the owner's
        // ⌘-clicked files further down vanished when a refresh, every 15 s
        // while a drive indexed, cut the list back to its first page — and
        // Delete then left them out).
        let limit = keepSelection ? max(Self.page, min(results.count, 20_000)) : Self.page
        searching = true
        searchQueue.async { [weak self] in
            let outcome = Result {
                if let o = opened { return try engine.byOpened(query: q, limit: limit, reverse: o) }
                return try engine.search(query: q, limit: limit, sort: sort, reverse: reverse)
            }
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                FreezeWatch.mark("search results")
                if keepSelection, NSEvent.pressedMouseButtons & 1 != 0 {
                    // A click or a selection box is under way: new results
                    // would move the files under the mouse. Shortly after.
                    self.schedule(now: false, keepSelection: true)
                    return
                }
                self.searching = false
                switch outcome {
                case var .success(r):
                    let (hits, dropped) = self.withoutGone(r.hits)
                    r.hits = hits
                    r.total -= UInt64(min(UInt64(dropped), r.total))
                    VideoFrames.noteDurations(r.hits)
                    // Reviewing: the file on screen stays on screen, wherever
                    // the new list puts it.
                    let shown = self.reviewIndex.flatMap { i in
                        self.reviewItems.indices.contains(i) ? self.reviewItems[i].path : nil }
                    self.results = r.hits
                    if self.sweep == nil, let shown, let at = r.hits.firstIndex(where: { $0.path == shown }) {
                        self.reviewIndex = at
                    }
                    self.fillOpened(r.hits.map(\.path), gen: gen)
                    self.total = r.total
                    self.problem = r.notes.first
                    self.loadWays(q, found: r.total, gen: gen)
                    if let i = self.reviewIndex, i < self.reviewItems.count {
                        // Reviewing (or What Is This?): the file on screen stays
                        // selected, so its details and suggested name still come.
                        self.selectOne(self.reviewItems[i].path)
                    } else if keepSelection {
                        // Only files known to be gone leave the selection: with
                        // more results than this page, the rest are kept.
                        if UInt64(r.hits.count) >= r.total {
                            let paths = Set(r.hits.map(\.path))
                            self.selection = self.selection.filter { paths.contains($0) }
                        }
                    } else {
                        self.selection = []
                    }
                case let .failure(e):
                    self.results = []
                    self.ways = []
                    self.total = 0
                    self.problem = (e as? LaserdotError)?.message ?? e.localizedDescription
                }
                if let p = self.pendingSelect, self.results.contains(where: { $0.path == p }) {
                    self.pendingSelect = nil
                    self.selectOne(p)
                }
                self.loadGroups(q, gen: gen)
                if self.viewMode == .groups { self.loadHitGroups() }
                if self.showRanges { self.loadHistograms() }
            }
        }
    }

    /// The filter sidebar: what the results have, with counts.
    private func loadGroups(_ q: String, gen: Int) {
        let engine = self.engine
        refineQueue.async { [weak self] in
            let g = engine.refinements(query: q)
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                FreezeWatch.mark("choices")
                // Drives are the sidebar's Places, not filters.
                // Assigned only when different: an equal list redrew every chip.
                let shown = g.filter { $0.id != "drive" }
                if shown != self.groups { self.groups = shown }
            }
        }
    }

    var canLoadMore: Bool { UInt64(results.count) < total }

    /// Loading the next page now (one at a time).
    private var loadingMore = false

    /// Called when a row near the end shows (the owner's lists keep going as
    /// you scroll, as in Finder; the button stays for keyboard users).
    func reached(_ h: Hit) {
        guard canLoadMore, !loadingMore, let i = results.firstIndex(where: { $0.path == h.path }), i >= results.count - 40 else { return }
        loadMore()
    }

    func loadMore() {
        guard !loadingMore else { return }
        loadingMore = true
        let gen = generation
        let q = effectiveQuery
        let (sort, reverse, engine, offset, opened) = (self.sort, self.reverse, self.engine, results.count, self.openedOrder)
        searchQueue.async { [weak self] in
            let r = opened != nil
                ? try? engine.byOpened(query: q, offset: offset, limit: Self.page, reverse: opened ?? false)
                : try? engine.search(query: q, limit: Self.page, offset: offset, sort: sort, reverse: reverse)
            DispatchQueue.main.async {
                self?.loadingMore = false
                guard let self, let r, gen == self.generation else { return }
                let hits = self.withoutGone(r.hits).hits
                VideoFrames.noteDurations(hits)
                self.results += hits
                self.fillOpened(r.hits.map(\.path), gen: gen)
            }
        }
    }

    /// Last opened (as macOS records it on each file) for the rows just
    /// loaded: read off the main thread, by the page, for the Last Opened
    /// column and the details.
    func fillOpened(_ paths: [String], gen: Int) {
        // Known ones from the cache (a refresh every few seconds while a drive
        // indexes must not read every file again); only new ones are read.
        let wanted = paths.filter { openedCache[$0] == nil }
        apply(openedCache, gen: gen)
        guard !wanted.isEmpty else { return }
        let engine = self.engine
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let times = engine.fileTimes(wanted)
            DispatchQueue.main.async {
                guard let self else { return }
                if self.openedCache.count > 50_000 { self.openedCache = [:] }
                for t in times { self.openedCache[t.path] = t.opened }
                guard gen == self.generation else { return }
                self.apply(self.openedCache, gen: gen)
            }
        }
    }

    private func apply(_ opened: [String: Int64], gen: Int) {
        guard !opened.isEmpty else { return }
        FreezeWatch.mark("last-opened dates")
        // Built aside, then set once: one redraw, not one per row.
        var next = results
        var changed = false
        for i in next.indices {
            if let o = opened[next[i].path], o != next[i].opened { next[i].opened = o; changed = true }
        }
        if changed { results = next }
    }

    /// The Last Opened column sorts the rows loaded (the engine does not
    /// keep these dates).
    func sortByOpened(reverse: Bool) {
        openedOrder = reverse
        schedule(now: true)
    }

    /// The list is in last-opened order over the whole search (nil: the
    /// usual sort). The engine reads each match's date.
    @Published var openedOrder: Bool?

    // MARK: selection

    /// The files on screen, in their order: the results, or in Groups the
    /// groups' files (open headings only).
    var shownHits: [Hit] {
        guard viewMode == .groups, looks == nil else { return results }
        var seen = Set<String>()
        return hitGroups.filter { !closedGroups.contains($0.id) }.flatMap(\.files).filter { seen.insert($0.path).inserted }
    }

    var selectedHits: [Hit] {
        let hits = shownHits.filter { selection.contains($0.path) }
        if hits.isEmpty, let x = extraSelected, selection == [x.path] { return [x] }
        return hits
    }

    /// A file from a Clean Up list shown in the inspector (it need not be in
    /// the results).
    var extraSelected: Hit?

    /// Clean Up: show this file in the inspector.
    func inspect(_ path: String, size: UInt64) {
        if results.contains(where: { $0.path == path }) { return selectOne(path) }
        extraSelected = Hit(path: path, kind: Palette.kind(ofExtension: (path as NSString).pathExtension), size: size)
        selectOne(path)
    }

    /// Select one file and make sure its details are (being) read — even
    /// when it was already the selection but its details are another file's
    /// (What Is This? then showed no suggested name).
    func selectOne(_ path: String) {
        if selection == [path] {
            if details?.path != path { selectionChanged() }
        } else {
            selection = [path]
        }
    }

    private func selectionChanged() {
        folderSummary = nil
        related = []
        guard selection.count == 1, let path = selection.first else {
            details = nil
            return
        }
        let engine = self.engine
        let isDir = selectedHits.first?.isDir ?? false
        infoQueue.async { [weak self] in
            guard DispatchQueue.main.sync(execute: { self?.selection == [path] }) else { return }
            let summary = isDir ? engine.folderSummary(path: path) : nil
            let related = isDir ? [] : engine.related(path: path)
            DispatchQueue.main.async {
                guard let self, self.selection == [path] else { return }
                self.folderSummary = summary
                self.related = related
            }
        }
        detailsQueue.async { [weak self] in
            // A connection that broke (the engine was busy, restarted…) is
            // remade on the next try: a hiccup must not leave the panel empty.
            var d = try? engine.details(path: path)
            for wait in [0.3, 1.0, 2.0] where d == nil {
                Thread.sleep(forTimeInterval: wait)
                guard DispatchQueue.main.sync(execute: { self?.selection == [path] }) else { return }
                d = try? engine.details(path: path)
            }
            DispatchQueue.main.async {
                guard let self, self.selection == [path] else { return }
                self.details = d
            }
        }
    }

    /// The files an action applies to: the selection, or the one clicked
    /// when it is not part of it (as in Finder).
    func targets(_ clicked: String?) -> [Hit] {
        if let c = clicked, !selection.contains(c) { return shownHits.filter { $0.path == c } }
        return selectedHits
    }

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
        guard let name = SavedViews.askName(L("rename.title"), current: h.name)?.trimmingCharacters(in: .whitespaces),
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
        let urls = results.map { URL(fileURLWithPath: $0.path) }
        let i = results.firstIndex { $0.path == first.path } ?? 0
        QuickLook.shared.toggle(urls, at: i)
    }

    /// Several files at once (⌘-click, then ⌫ or the bottom bar's button):
    /// in the background, so hundreds don't freeze the window; one ⌘Z each.
    func trashSelected(_ hits: [Hit], undo: UndoManager?) {
        guard !hits.isEmpty else { return }
        if hits.count == 1 { return trash(hits, undo: undo) }
        trashInBackground(hits.map(\.path), undo: undo) { _, _ in }
    }

    /// Move to the Trash, undoable (⌘Z) through the window's undo manager.
    func trash(_ hits: [Hit], undo: UndoManager?) {
        trashPaths(hits.map(\.path), undo: undo)
    }

    func trashPaths(_ paths: [String], undo: UndoManager?) {
        guard !paths.isEmpty else { return }
        var moved: [(from: URL, to: URL)] = []
        var failed = 0
        for path in paths {
            let url = URL(fileURLWithPath: path)
            var out: NSURL?
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &out)
                if let to = out as URL? { moved.append((url, to)) }
            } catch {
                failed += 1
            }
        }
        let gone = Set(moved.map(\.from.path))
        results.removeAll { gone.contains($0.path) }
        selection.subtract(gone)
        noteGone(gone)
        total -= UInt64(min(UInt64(gone.count), total))
        if failed == 0 {
            notice = String(format: L("notice.trashed"), moved.count)
        } else {
            trouble = String(format: L("notice.trashedSome"), moved.count, failed)
        }
        undo?.registerUndo(withTarget: self) { model in model.restore(moved, undo: undo) }
        undo?.setActionName(L("action.trash"))
        tellEngine(moved.map(\.from))
        DriveHistory.noteCleanup(trashed: moved.map(\.to))
    }

    /// Many files to the Trash (duplicates) off the main thread — a drive
    /// may be slow — with macOS's own Trash call, undoable like `trashPaths`.
    /// `done` gets the paths that went and how many could not.
    func trashInBackground(_ paths: [String], undo: UndoManager?, done: @escaping (Set<String>, Int) -> Void) {
        guard !paths.isEmpty else { return done([], 0) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var moved: [(from: URL, to: URL)] = []
            var failed = 0
            for path in paths {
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

    private func restore(_ moved: [(from: URL, to: URL)], undo: UndoManager?) {
        var back: [(from: URL, to: URL)] = []
        for m in moved where (try? FileManager.default.moveItem(at: m.to, to: m.from)) != nil {
            back.append(m)
        }
        notice = String(format: L("notice.restored"), back.count)
        undo?.registerUndo(withTarget: self) { model in model.trashPaths(back.map(\.from.path), undo: undo) }
        tellEngine(back.map(\.from))
        schedule(now: true, keepSelection: true)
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

    /// Apply the tray after one confirmation: the Trash for some, a folder
    /// (chosen now) for the others; one Undo puts everything back.
    func applyTray(undo: UndoManager?) {
        guard !tray.isEmpty else { return }
        let toTrash = tray.values.filter { $0.action == .trash }.map(\.hit.path)
        let toMove = tray.values.filter { $0.action == .move }.map(\.hit.path)
        let alert = NSAlert()
        alert.messageText = String(format: L("tray.confirm.title"), tray.count, bytesText(trayBytes))
        alert.informativeText = String(format: L("tray.confirm.detail"), toTrash.count, toMove.count)
        alert.addButton(withTitle: L("tray.apply"))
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
        // window); each part is undone on its own (Edit ▸ Undo twice).
        clearTray()
        trashInBackground(toTrash, undo: undo) { [weak self] _, _ in
            if let folder, let self, !toMove.isEmpty { self.moveInBackground(toMove, to: folder, undo: undo) }
        }
        if toTrash.isEmpty, let folder { moveInBackground(toMove, to: folder, undo: undo) }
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
    @Published private(set) var moving: Moving?
    private var stopMove = false
    func stopMoving() { stopMove = true }

    func moveInBackground(_ paths: [String], to folder: URL, undo: UndoManager?) {
        guard moving == nil else { return }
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
            }
        }
    }

    /// A folder's place as the window names it: a drive's name, or the folder's.
    private func placeName(_ path: String) -> String {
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

enum TrayAction: String { case trash, move }

struct TrayItem {
    let hit: Hit
    let action: TrayAction
}

// MARK: browsing (0.1.37)

extension LibraryModel {
    /// The place as the engine names it: "" everywhere, "local", a drive.
    var placeName: String {
        switch place {
        case .everywhere: return ""
        case .thisMac: return "local"
        case let .drive(name): return name
        }
    }

    /// Groups: the results in headings, from the engine (24 files each).
    func loadHitGroups() {
        guard looks == nil else { return }
        hitGroupsGen += 1
        let gen = hitGroupsGen
        let (q, by, engine) = (effectiveQuery, groupBy, self.engine)
        groupsLoading = true
        browseQueue.async { [weak self] in
            let g = (try? engine.groups(query: q, by: by, per: 24)) ?? []
            DispatchQueue.main.async {
                guard let self, gen == self.hitGroupsGen else { return }
                self.hitGroups = g
                self.groupsLoading = false
            }
        }
    }

    /// Show All of a group: its files in the list.
    func showAll(_ g: HitGroup) {
        guard !g.token.isEmpty else { return }
        text = (text.trimmingCharacters(in: .whitespaces) + " " + g.token).trimmingCharacters(in: .whitespaces)
        closeSuggestions()
        viewMode = .list
    }

    /// A detail clicked in the inspector: the files that share it (⌘-click:
    /// added to the search instead).
    func follow(_ filter: String, adding: Bool) {
        if adding {
            text = (text.trimmingCharacters(in: .whitespaces) + " " + filter).trimmingCharacters(in: .whitespaces)
        } else {
            activeView = nil
            filters = [:]
            excluded = []
            text = filter
        }
        closeSuggestions()
        schedule(now: true)
    }

    /// A search word for a folder: in:"<path>".
    static func inFolder(_ path: String) -> String {
        "in:\"" + path.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// A related file followed: its folder, with it selected.
    func show(_ h: Hit) {
        looks = nil
        switch place {
        case .thisMac where h.volume != nil: place = .everywhere
        case let .drive(name) where h.volume != name: place = .everywhere
        default: break
        }
        pendingSelect = h.path
        follow(Self.inFolder((h.path as NSString).deletingLastPathComponent), adding: false)
    }

    /// Looks Like This: pictures that look like h, in the place.
    func looksLike(_ h: Hit) {
        looks = LooksState(path: h.path, name: h.name)
        results = []
        total = 0
        selection = []
        runLooks()
    }

    /// Read more pictures (each call compares more of them).
    func keepLooking() {
        guard looks?.running == false else { return }
        looks?.running = true
        looks?.problem = nil
        runLooks()
    }

    func closeLooks() {
        guard looks != nil else { return }
        looks = nil
        schedule(now: true)
    }

    private func runLooks() {
        guard let l = looks else { return }
        let (engine, path, place) = (self.engine, l.path, placeName)
        browseQueue.async { [weak self] in
            let r = Result { try engine.looksLike(path: path, place: place) }
            DispatchQueue.main.async {
                guard let self, self.looks?.path == path else { return }
                switch r {
                case let .success(res):
                    self.looks?.result = res
                    self.results = res.hits.map(\.hit)
                    self.total = UInt64(res.hits.count)
                case let .failure(e):
                    self.looks?.problem = (e as? LaserdotError)?.message ?? e.localizedDescription
                }
                self.looks?.running = false
            }
        }
    }
}
