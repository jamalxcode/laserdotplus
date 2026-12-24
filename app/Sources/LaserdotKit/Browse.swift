import Foundation

// Browsing (0.1.37): the list in groups, what a folder holds, the files that
// don't fit their folder, the files related to one, pictures that look alike.

extension Wire {
    public struct Group: Decodable, Sendable {
        public var label: String
        public var token: String
        public var count: UInt64
        public var bytes: UInt64
        public var files: [Hit]

        enum CodingKeys: String, CodingKey { case label, token, count, bytes, files }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
            token = try c.decodeIfPresent(String.self, forKey: .token) ?? ""
            count = try c.decodeIfPresent(UInt64.self, forKey: .count) ?? 0
            bytes = try c.decodeIfPresent(UInt64.self, forKey: .bytes) ?? 0
            files = try c.decodeIfPresent([Hit].self, forKey: .files) ?? []
        }
    }

    public struct KindCount: Decodable, Sendable, Hashable {
        public var kind: String
        public var count: UInt64
        public var bytes: UInt64
    }

    public struct DetailCount: Decodable, Sendable, Hashable {
        public var field: String
        public var value: String
        public var count: UInt64
    }

    public struct FolderSummary: Decodable, Sendable {
        public var path: String
        public var files: UInt64
        public var folders: UInt64
        public var bytes: UInt64
        public var kinds: [KindCount]
        public var oldest: Int64
        public var newest: Int64
        public var top: [DetailCount]
        public var biggest: [Hit]

        enum CodingKeys: String, CodingKey { case path, files, folders, bytes, kinds, oldest, newest, top, biggest }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
            files = try c.decodeIfPresent(UInt64.self, forKey: .files) ?? 0
            folders = try c.decodeIfPresent(UInt64.self, forKey: .folders) ?? 0
            bytes = try c.decodeIfPresent(UInt64.self, forKey: .bytes) ?? 0
            kinds = try c.decodeIfPresent([KindCount].self, forKey: .kinds) ?? []
            oldest = try c.decodeIfPresent(Int64.self, forKey: .oldest) ?? 0
            newest = try c.decodeIfPresent(Int64.self, forKey: .newest) ?? 0
            top = try c.decodeIfPresent([DetailCount].self, forKey: .top) ?? []
            biggest = try c.decodeIfPresent([Hit].self, forKey: .biggest) ?? []
        }
    }

    /// A hit with a few fields more, side by side in the same object (Go
    /// embeds the hit): an odd file's reason, a related file's, a
    /// look-alike's distance.
    public struct Tagged: Decodable, Sendable {
        public var hit: Hit
        public var reason: String
        public var detail: String
        public var own: String
        public var distance: Int

        enum CodingKeys: String, CodingKey { case reason, detail, own, distance }

        public init(from decoder: Decoder) throws {
            hit = try Hit(from: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
            detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
            own = try c.decodeIfPresent(String.self, forKey: .own) ?? ""
            distance = try c.decodeIfPresent(Int.self, forKey: .distance) ?? 0
        }
    }

    public struct Looks: Decodable, Sendable {
        public var hits: [Tagged]
        public var checked: UInt64
        public var total: UInt64
        public var done: Bool

        enum CodingKeys: String, CodingKey { case hits, checked, total, done }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hits = try c.decodeIfPresent([Tagged].self, forKey: .hits) ?? []
            checked = try c.decodeIfPresent(UInt64.self, forKey: .checked) ?? 0
            total = try c.decodeIfPresent(UInt64.self, forKey: .total) ?? 0
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? true
        }
    }
}

/// One heading of the grouped list.
public struct HitGroup: Identifiable, Sendable {
    public var id: String { token.isEmpty ? "-" + label : token }
    public var label: String
    /// Narrows the search to this group ("" for the files without the detail).
    public var token: String
    public var count: UInt64
    public var bytes: UInt64
    public var files: [Hit]
}

/// What a folder holds.
public struct FolderSummary: Sendable {
    public var path: String
    public var files: UInt64
    public var folders: UInt64
    public var bytes: UInt64
    public var kinds: [Wire.KindCount]
    public var oldest: Int64
    public var newest: Int64
    public var top: [Wire.DetailCount]
    public var biggest: [Hit]
}

/// A file with why it is listed: an odd one out ("kind", "resolution",
/// "bigger", "smaller"), a related file ("looks", "shoot", "place", "album",
/// "artist", "length", "folder"), or a look-alike (its distance).
public struct TaggedHit: Identifiable, Sendable {
    public var id: String { hit.path }
    public var hit: Hit
    public var reason: String
    public var detail: String
    public var own: String
    public var distance: Int

    init(_ t: Wire.Tagged) {
        hit = Hit(t.hit)
        reason = t.reason
        detail = t.detail
        own = t.own
        distance = t.distance
    }
}

/// Pictures that look like one, so far.
public struct LooksResult: Sendable {
    public var hits: [TaggedHit]
    public var checked: UInt64
    public var total: UInt64
    public var done: Bool
}

extension Engine {
    /// The results of `query` split by `by` (year, month, folder, kind, res,
    /// artist…), `per` files in each.
    public func groups(query: String, by: String, per: Int) throws -> [HitGroup] {
        try longCall(longJobConnection(), .groups(query: query, by: by, per: per), as: [Wire.Group].self).map {
            HitGroup(label: $0.label, token: $0.token, count: $0.count, bytes: $0.bytes, files: $0.files.map(Hit.init))
        }
    }

    /// What the folder at `path` holds; nil when the daemon cannot say.
    public func folderSummary(path: String) -> FolderSummary? {
        // A connection of its own: never held up behind (or holding up) the
        // suggestions while typing.
        guard let s = try? longCall(longJobConnection(), .folderSummary(path: path), as: Wire.FolderSummary.self) else { return nil }
        return FolderSummary(path: s.path, files: s.files, folders: s.folders, bytes: s.bytes, kinds: s.kinds,
                             oldest: s.oldest, newest: s.newest, top: s.top, biggest: s.biggest.map(Hit.init))
    }

    /// The files of `place` ("" everywhere, "local", a drive's name) that
    /// don't fit their folder.
    public func oddOnesOut(place: String) throws -> [TaggedHit] {
        try longCall(longJobConnection(), .odd(place: place), as: [Wire.Tagged].self).map(TaggedHit.init)
    }

    /// Files related to the one at `path` (empty when the daemon cannot say).
    public func related(path: String) -> [TaggedHit] {
        guard let r = try? longCall(longJobConnection(), .related(path: path), as: [Wire.Tagged].self) else { return [] }
        return r.map(TaggedHit.init)
    }

    /// Pictures of `place` that look like the one at `path`; each call reads
    /// more of them (within a few seconds), so ask again until `done`.
    public func looksLike(path: String, place: String) throws -> LooksResult {
        let l = try longCall(longJobConnection(), .looksLike(path: path, place: place), as: Wire.Looks.self)
        return LooksResult(hits: l.hits.map(TaggedHit.init), checked: l.checked, total: l.total, done: l.done)
    }
}

// MARK: exploring (0.1.38)

/// One bar of a range slider: the files from `lo` to `hi`, as the field's
/// filter takes them (bars i…j are `field:bins[i].lo..bins[j].hi`).
public struct HistogramBin: Decodable, Sendable, Hashable {
    public var lo: String
    public var hi: String
    public var loText: String
    public var hiText: String
    public var count: UInt64

    enum CodingKeys: String, CodingKey {
        case lo, hi, count
        case loText = "lo_text"
        case hiText = "hi_text"
    }
}

public struct Histogram: Decodable, Sendable, Hashable {
    public var field: String
    public var bins: [HistogramBin]
    public var total: UInt64

    enum CodingKeys: String, CodingKey { case field, bins, total }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = try c.decode(String.self, forKey: .field)
        bins = try c.decodeIfPresent([HistogramBin].self, forKey: .bins) ?? []
        total = try c.decodeIfPresent(UInt64.self, forKey: .total) ?? 0
    }
}

/// One thing several files have in common, as a search word.
public struct SharedFact: Decodable, Sendable, Hashable, Identifiable {
    public var id: String { token }
    public var field: String
    public var value: String
    public var token: String
}

extension Engine {
    /// How the files `query` finds spread over `field`; nil when the engine
    /// cannot say. A connection of its own (never behind the suggestions).
    public func histogram(query: String, field: String) -> Histogram? {
        try? longCall(longJobConnection(), .histogram(query: query, field: field), as: Histogram.self)
    }

    /// What every file at `paths` shares, the most telling first.
    /// For each file, how many other indexed files have its name and size
    /// (only files with a copy are listed; nothing is read).
    public func copies(paths: [String]) -> [String: Int] {
        ((try? longCall(longJobConnection(), .copies(paths: paths), as: [String: Int]?.self)) ?? nil) ?? [:]
    }

    public func common(paths: [String]) throws -> [SharedFact] {
        try longCall(longJobConnection(), .common(paths: paths), as: [SharedFact]?.self) ?? []
    }

    /// A search for files like the one at `path`, compared by `by`; throws
    /// the engine's reason when the file does not say (no place, no length…).
    public func similar(path: String, by: String) throws -> String {
        try longCall(longJobConnection(), .similarBy(path: path, by: by), as: String.self)
    }
}
