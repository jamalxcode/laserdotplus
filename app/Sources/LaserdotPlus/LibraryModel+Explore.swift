import AppKit
import LaserdotKit

/// Exploring (0.1.38): range sliders, What These Have in Common, Similar by….
extension LibraryModel {
    static let rangeFields = ["fsize", "duration", "modified", "height"]

    /// Each measure's bars for the search without its own range (so a range
    /// can be dragged again over every bar). Off the main thread.
    func loadHistograms() {
        guard showRanges, looks == nil else { return }
        histogramsGen += 1
        let gen = histogramsGen
        let engine = self.engine
        let queries = Self.rangeFields.map { ($0, effectiveQuery(without: "range." + $0)) }
        rangesQueue.async { [weak self] in
            var out: [String: Histogram] = [:]
            for (field, q) in queries {
                if let h = engine.histogram(query: q, field: field) { out[field] = h }
            }
            DispatchQueue.main.async {
                guard let self, gen == self.histogramsGen else { return }
                self.histograms = out
            }
        }
    }

    /// Bars i…j of a measure chosen.
    func chooseRange(_ field: String, _ h: Histogram, from i: Int, to j: Int) {
        let (a, b) = (min(i, j), max(i, j))
        guard h.bins.indices.contains(a), h.bins.indices.contains(b) else { return }
        // Every bar: no range at all.
        if a == 0 && b == h.bins.count - 1 { return setRange(field, token: nil, label: "") }
        let token = field + ":" + h.bins[a].lo + ".." + h.bins[b].hi
        setRange(field, token: token, label: L("ranges." + field) + " " + h.bins[a].loText + "–" + h.bins[b].hiText)
    }

    // MARK: what these have in common

    func showCommon(_ hits: [Hit]) {
        let paths = hits.filter { !$0.isDir }.map(\.path)
        guard paths.count >= 2 else { NSSound.beep(); return }
        commonGen += 1
        let gen = commonGen
        common = CommonState(files: paths.count)
        let engine = self.engine
        browseQueue.async { [weak self] in
            let r = Result { try engine.common(paths: paths) }
            DispatchQueue.main.async {
                guard let self, gen == self.commonGen, self.common != nil else { return }
                switch r {
                case let .success(facts):
                    self.common?.facts = facts
                    self.common?.chosen = Set(facts.map(\.token))
                case let .failure(e):
                    self.common?.problem = (e as? LaserdotError)?.message ?? e.localizedDescription
                }
                self.common?.loading = false
                self.countCommon()
            }
        }
    }

    /// The chosen facts as one search, in the order they are listed.
    var commonQuery: String {
        guard let c = common else { return "" }
        return c.facts.filter { c.chosen.contains($0.token) }.map(\.token).joined(separator: " ")
    }

    func toggleFact(_ f: SharedFact) {
        guard common != nil else { return }
        if common!.chosen.contains(f.token) { common!.chosen.remove(f.token) } else { common!.chosen.insert(f.token) }
        countCommon()
    }

    /// How many files the chosen facts find, here.
    func countCommon() {
        commonGen += 1
        let gen = commonGen
        common?.count = nil
        let q = commonQuery
        guard !q.isEmpty else { return }
        let full = ([q] + [place.token].compactMap { $0 }).joined(separator: " ")
        let engine = self.engine
        browseQueue.async { [weak self] in
            let n = (try? engine.search(query: full, limit: 1))?.total
            DispatchQueue.main.async {
                guard let self, gen == self.commonGen else { return }
                self.common?.count = n
            }
        }
    }

    /// Show the files that share the chosen facts.
    func applyCommon() {
        let q = commonQuery
        common = nil
        guard !q.isEmpty else { return }
        follow(q, adding: false)
    }

    // MARK: similar by…

    /// Find Similar by one way ("look" is Looks Like This). A file that does
    /// not say (no place, no length) gets a note saying so.
    func findSimilar(_ h: Hit, by: String) {
        if by == "look" { return looksLike(h) }
        let engine = self.engine
        browseQueue.async { [weak self] in
            let r = Result { try engine.similar(path: h.path, by: by) }
            DispatchQueue.main.async {
                guard let self else { return }
                switch r {
                case let .success(q) where !q.isEmpty:
                    self.follow(q, adding: false)
                case let .failure(e):
                    self.notice = String(format: L("similar.cannot"), h.name, (e as? LaserdotError)?.message ?? e.localizedDescription)
                default:
                    NSSound.beep()
                }
            }
        }
    }

    /// The ways that make sense for a file of this kind.
    static func similarWays(_ h: Hit) -> [String] {
        switch h.kind {
        case "image": return ["look", "shoot", "place", "size", "name", "type"]
        case "video": return ["length", "shoot", "place", "size", "name", "type"]
        case "audio": return ["length", "size", "name", "type"]
        default: return ["size", "name", "type"]
        }
    }
}
