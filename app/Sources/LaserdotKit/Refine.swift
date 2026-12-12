import Foundation

/// One choice among a search's results ("1080p", 12 of them): choosing it
/// adds `token` to the query. `key`, when set, names words the app shows
/// instead of `label` ("With sound").
public struct RefineOption: Codable, Equatable, Hashable, Sendable {
    public let token: String
    public let label: String
    public let key: String?
    /// Results it gives with the other groups' choices applied (0: greyed).
    public let count: UInt64
    /// The search already has it (`token` is then as written there).
    public let selected: Bool?
    /// The search leaves it out (`token` is the "-" word as written there).
    public let excluded: Bool?
    /// A mounted drive Laserdot cannot search yet: its mount, and why
    /// (`unindexed`, `detached`, `locked`). Choosing it offers to index (or
    /// unlock, or attach) the drive instead of narrowing the search.
    public let mount: String?
    public let state: String?

    public var isSelected: Bool { selected ?? false }
    public var isExcluded: Bool { excluded ?? false }
    public var isWaitingDrive: Bool { mount != nil && state != nil }

    public init(token: String, label: String, key: String?, count: UInt64, selected: Bool? = nil, excluded: Bool? = nil,
                mount: String? = nil, state: String? = nil) {
        self.token = token
        self.label = label
        self.key = key
        self.count = count
        self.selected = selected
        self.excluded = excluded
        self.mount = mount
        self.state = state
    }
}

/// Choices about one attribute (`id`: resolution, sound, shape, length,
/// codec, hdr, camera, place, picture, artist, album, genre, type, modified,
/// size).
public struct RefineGroup: Codable, Equatable, Hashable, Sendable {
    public let id: String
    /// Related groups, shown together and shaded alike (where, what, file,
    /// picture, time, photo, music); nil from an older daemon.
    public let family: String?
    public let options: [RefineOption]

    public init(id: String, family: String? = nil, options: [RefineOption]) {
        self.id = id
        self.family = family
        self.options = options
    }
}

/// Groups of one family, side by side in one shaded band.
public struct RefineBand: Equatable, Sendable {
    public let family: String
    public let groups: [RefineGroup]
}

extension Engine {
    /// The attributes `query`'s results have to choose from, with counts
    /// (empty when the daemon has no such request, or nothing narrows).
    public func refinements(query: String) -> [RefineGroup] {
        guard let answer = guide(.refine(query: query), as: [RefineGroup].self) else { return [] }
        return answer ?? []
    }

    /// For a search that found nothing: what to drop to find something
    /// (empty when the daemon cannot say). `keep`: parts never offered.
    public func relax(query: String, keep: [String]) -> [Wire.Relax] {
        guard let answer = guide(.relax(query: query, keep: keep), as: [Wire.Relax].self) else { return [] }
        return answer ?? []
    }

    /// Suggestions for the word at `cursor` (Unicode scalars) of `query`,
    /// counted in `place` (its volume: word, or "").
    public func suggestions(query: String, cursor: Int, place: String) -> [Wire.Suggestion] {
        guard let answer = guide(.suggest(query: query, cursor: cursor, place: place), as: [Wire.Suggestion].self) else { return [] }
        return answer ?? []
    }

    /// A search for files like the one at `path`; nil when the daemon
    /// cannot say.
    public func similar(path: String) -> String? {
        guard let answer = guide(.similar(path: path), as: String.self) else { return nil }
        return answer
    }

    /// Two places compared ("local" or a drive's name), on a connection of
    /// its own (a big drive takes a moment).
    public func compare(a: String, b: String, scope: String, mode: String, limit: Int = 2000) throws -> Comparison {
        let r = try longCall(longJobConnection(), .compare(request: Wire.CompareRequest(a: a, b: b, scope: scope, mode: mode, limit: limit)),
                             as: Wire.Comparison.self)
        return Comparison(onlyA: r.onlyA, onlyB: r.onlyB, both: r.both, bytes: r.bytes, files: r.files.map(Hit.init))
    }

}

/// The choice row's rules, as plain functions (unit-tested in
/// RefineLogicTests; the app's model only calls them).
public enum RefineLogic {
    /// The query after clicking `o` (in `group`): a chosen value leaves it;
    /// another value of a group with a choice takes that choice's place (a
    /// video has one resolution); otherwise it is added. Choices go in front
    /// of the typed words (they show as pills; the words stay where typing
    /// goes on).
    public static func applying(_ o: RefineOption, in group: RefineGroup?, to query: String) -> String {
        var q = query
        if o.isSelected {
            return removing(o.token, from: q).trimmingCharacters(in: .whitespaces)
        }
        if let current = group?.options.first(where: { $0.isSelected && !$0.isExcluded }) {
            q = removing(current.token, from: q)
        }
        return prepending(o.token, to: q)
    }

    /// `token` in front of the query (the choices come first).
    public static func prepending(_ token: String, to query: String) -> String {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? token : token + " " + q
    }

    /// The query without one token (as written in it), spaces tidied.
    public static func removing(_ token: String, from q: String) -> String {
        var words = q.components(separatedBy: " ")
        if let i = words.firstIndex(of: token) {
            words.remove(at: i)
        } else if let r = q.range(of: token) {
            words = q.replacingCharacters(in: r, with: "").components(separatedBy: " ")
        }
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The calm view of the choices (the owner: "less cluttered … hide
    /// choices that are not applicable, and have a way of getting them
    /// back"): values that would give nothing are left out, each group shows
    /// its `perGroup` values with the most results (in their usual order),
    /// and only the first `bandLimit` families show. `hidden` counts what was
    /// left out, for the "More choices (N)" button; expanded shows everything.
    /// Groups that rarely help a review (how a file was made, a data file's
    /// columns): only under More choices (the owner's UI critique).
    public static let technical: Set<String> = ["software", "column", "rows", "codec", "hdr", "chapters"]

    public static func compact(_ groups: [RefineGroup], expanded: Bool,
                               perGroup: Int = 4, bandLimit: Int = 4) -> (shown: [RefineGroup], hidden: Int) {
        if expanded { return (groups, 0) }
        var shown: [RefineGroup] = []
        var hidden = 0
        var families: [String] = []
        for g in groups {
            if technical.contains(g.id) {
                hidden += g.options.count
                continue
            }
            let family = g.family ?? g.id
            if !families.contains(family) { families.append(family) }
            guard families.count <= bandLimit else {
                hidden += g.options.count
                continue
            }
            // A drive with no index yet stays in sight: it is how to index it.
            let applicable = g.options.filter { $0.count > 0 || $0.isWaitingDrive }
            hidden += g.options.count - applicable.count
            var keep = applicable
            if keep.count > perGroup {
                let top = Set(applicable.sorted { $0.count > $1.count }.prefix(perGroup).map(\.token))
                keep = applicable.filter { top.contains($0.token) }
                hidden += applicable.count - keep.count
            }
            if !keep.isEmpty { shown.append(RefineGroup(id: g.id, family: g.family, options: keep)) }
        }
        return (shown, hidden)
    }

    /// All the choices, arranged so what can be chosen leads (the owner: "the
    /// many choices that are shown but not available, shrunk because they
    /// can't be chosen … rearrange to make it more logical and clear"):
    /// within a group the values that give results come first (in their
    /// usual order), then those that give none; within a family the groups
    /// with something to choose come first; families with nothing to choose
    /// go to the end. A drive waiting to be indexed counts as choosable.
    public static func arranged(_ groups: [RefineGroup]) -> [RefineGroup] {
        func live(_ o: RefineOption) -> Bool { o.count > 0 || o.isWaitingDrive }
        let sorted = groups.map { g in
            RefineGroup(id: g.id, family: g.family, options: g.options.filter(live) + g.options.filter { !live($0) })
        }
        var families: [String] = []
        var byFamily: [String: [RefineGroup]] = [:]
        for g in sorted {
            let f = g.family ?? g.id
            if byFamily[f] == nil { families.append(f) }
            byFamily[f, default: []].append(g)
        }
        func hasLive(_ g: RefineGroup) -> Bool { g.options.contains(where: live) }
        let ordered = families.map { f -> [RefineGroup] in
            let gs = byFamily[f] ?? []
            return gs.filter(hasLive) + gs.filter { !hasLive($0) }
        }
        return ordered.filter { $0.contains(where: hasLive) }.flatMap { $0 }
            + ordered.filter { !$0.contains(where: hasLive) }.flatMap { $0 }
    }

    /// The choice row top down (the owner: "starting large then going
    /// granular, with related properties"): consecutive groups of one family
    /// form a band, shaded by its family. The daemon sends them in order.
    public static func bands(_ groups: [RefineGroup]) -> [RefineBand] {
        var out: [RefineBand] = []
        for g in groups {
            let f = g.family ?? g.id
            if let last = out.last, last.family == f {
                out[out.count - 1] = RefineBand(family: f, groups: last.groups + [g])
            } else {
                out.append(RefineBand(family: f, groups: [g]))
            }
        }
        return out
    }

}
