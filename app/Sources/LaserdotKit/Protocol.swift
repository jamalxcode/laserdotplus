import Foundation

// The daemon protocol (spec §13.2a): one JSON object per line over the Unix
// socket next to the index. These types mirror the Rust `Request` enum and
// the result structs of laserdot-core field for field (snake_case on the
// wire); the Go laserdotd speaks the same format. Decoding is lenient where
// the daemons differ harmlessly: a missing or `null` list decodes as empty.

/// One call to laserdotd. Encoded as `{"op": "<snake_case>", ...fields}`.
public enum DaemonRequest: Encodable, Sendable {
    case ping
    case status
    case search(query: String, sort: SortKey = .relevance, reverse: Bool = false, offset: Int = 0, limit: Int = 100, typo: Bool = true)
    case index(path: String)
    /// Laserdot+: everything known about one file, for the details panel.
    case details(path: String)
    /// Laserdot+: the junk under a folder ("" every place); walks the disk.
    case junk(path: String)
    case fileTimes(paths: [String])
    case junkFound(from: Int)
    case waitChange(since: UInt64)
    case junkIndexed(path: String)
    case byOpened(query: String, offset: Int, limit: Int, reverse: Bool)
    case junkStop
    case broken(query: String)
    case checksumStatus(mount: String)
    case checksumSave(mount: String)
    case checksumCheck(mount: String)
    case checksumProgress
    case checksumStop
    case refresh
    case roots
    case shutdown
    /// Mounted drives and their index state (spec §9.6).
    case drives
    case driveIndex(mount: String, passphrase: String?)
    case driveAttach(mount: String, passphrase: String?)
    case driveDelete(mount: String)
    case driveEject(mount: String)
    /// Find duplicates (spec §4).
    case dupes(options: Wire.DupeOptions)
    /// Stop the running duplicate scan early; it answers with what it found.
    case dupesStop
    /// Laserdot+: the groups the running duplicate scan has found so far.
    case dupesFound
    /// Dry run of a cleanup (spec §4.4).
    case cleanupPlan(request: Wire.CleanupRequest)
    /// What a search's results have to choose from (resolutions, sound, type…).
    case refine(query: String)
    /// The app changed files in this folder: list it again now.
    case touched(path: String)
    /// A folder's entries by size ("" = the indexed folders).
    case storage(path: String, limit: Int)
    /// Pause or resume background work (battery, heat, Low Power Mode).
    case background(paused: Bool)
    /// For a search that found nothing: the parts whose removal finds
    /// something (never those in `keep`).
    case relax(query: String, keep: [String])
    /// A search for files like the one at `path`.
    case similar(path: String)
    /// Suggestions for the word at `cursor` (a Unicode-scalar offset), with
    /// counts in `place` (a volume: word, or "" for everywhere).
    case suggest(query: String, cursor: Int, place: String)
    /// Two places compared.
    case compare(request: Wire.CompareRequest)
    /// Browsing (0.1.37): the results of `query` in groups by `by`, `per`
    /// files in each; what a folder holds; the files of a place that don't
    /// fit their folder; the files related to one; pictures that look alike.
    case groups(query: String, by: String, per: Int)
    case folderSummary(path: String)
    case odd(place: String)
    case related(path: String)
    case looksLike(path: String, place: String)
    /// Exploring (0.1.38): how `query`'s files spread over `field` (fsize,
    /// duration, modified, height); what several files share; files like
    /// one in one way (place, shoot, length, size, name, type).
    case histogram(query: String, field: String)
    case common(paths: [String])
    case copies(paths: [String])
    case similarBy(path: String, by: String)

    /// The `op` tag.
    public var op: String {
        switch self {
        case .ping: return "ping"
        case .status: return "status"
        case .search: return "search"
        case .index: return "index"
        case .details: return "details"
        case .junk: return "junk"
        case .fileTimes: return "file_times"
        case .junkFound: return "junk_found"
        case .junkStop: return "junk_stop"
        case .waitChange: return "wait_change"
        case .junkIndexed: return "junk_indexed"
        case .byOpened: return "by_opened"
        case .broken: return "broken"
        case .checksumStatus: return "checksum_status"
        case .checksumSave: return "checksum_save"
        case .checksumCheck: return "checksum_check"
        case .checksumProgress: return "checksum_progress"
        case .checksumStop: return "checksum_stop"
        case .storage: return "storage"
        case .background: return "background"
        case .refresh: return "refresh"
        case .roots: return "roots"
        case .shutdown: return "shutdown"
        case .drives: return "drives"
        case .driveIndex: return "drive_index"
        case .driveAttach: return "drive_attach"
        case .driveDelete: return "drive_delete"
        case .driveEject: return "drive_eject"
        case .dupes: return "dupes"
        case .dupesStop: return "dupes_stop"
        case .dupesFound: return "dupes_found"
        case .cleanupPlan: return "cleanup_plan"
        case .refine: return "refine"
        case .touched: return "touched"
        case .relax: return "relax"
        case .similar: return "similar"
        case .suggest: return "suggest"
        case .compare: return "compare"
        case .groups: return "groups"
        case .folderSummary: return "folder_summary"
        case .odd: return "odd"
        case .related: return "related"
        case .looksLike: return "looks_like"
        case .histogram: return "histogram"
        case .common: return "common"
        case .copies: return "copies"
        case .similarBy: return "similar"
        }
    }

    private enum Key: String, CodingKey {
        case op, query, sort, reverse, offset, limit, typo, path, paths, mount, passphrase, options, request, paused
        case cursor, place, by
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(op, forKey: .op)
        switch self {
        case let .search(query, sort, reverse, offset, limit, typo):
            try c.encode(query, forKey: .query)
            try c.encode(sort, forKey: .sort)
            try c.encode(reverse, forKey: .reverse)
            try c.encode(offset, forKey: .offset)
            try c.encode(limit, forKey: .limit)
            try c.encode(typo, forKey: .typo)
        case let .index(path), let .details(path), let .junk(path), let .touched(path), let .junkIndexed(path),
             let .similar(path), let .folderSummary(path), let .related(path):
            try c.encode(path, forKey: .path)
        case let .groups(query, by, per):
            try c.encode(query, forKey: .query)
            try c.encode(by, forKey: .by)
            try c.encode(per, forKey: .limit)
        case let .odd(place):
            try c.encode(place, forKey: .place)
        case let .histogram(query, field):
            try c.encode(query, forKey: .query)
            try c.encode(field, forKey: .by)
        case let .common(paths), let .copies(paths):
            try c.encode(paths, forKey: .paths)
        case let .similarBy(path, by):
            try c.encode(path, forKey: .path)
            try c.encode(by, forKey: .by)
        case let .looksLike(path, place):
            try c.encode(path, forKey: .path)
            try c.encode(place, forKey: .place)
        case let .driveDelete(mount), let .driveEject(mount),
             let .checksumStatus(mount), let .checksumSave(mount), let .checksumCheck(mount):
            try c.encode(mount, forKey: .mount)
        case let .driveIndex(mount, passphrase), let .driveAttach(mount, passphrase):
            try c.encode(mount, forKey: .mount)
            try c.encodeIfPresent(passphrase, forKey: .passphrase)
        case let .dupes(options):
            try c.encode(options, forKey: .options)
        case let .cleanupPlan(request):
            try c.encode(request, forKey: .request)
        case let .compare(request):
            try c.encode(request, forKey: .request)
        case let .relax(query, keep):
            try c.encode(query, forKey: .query)
            try c.encode(keep, forKey: .paths)
        case let .suggest(query, cursor, place):
            try c.encode(query, forKey: .query)
            try c.encode(cursor, forKey: .cursor)
            try c.encode(place, forKey: .place)
        case let .refine(query), let .broken(query):
            try c.encode(query, forKey: .query)
        case let .junkFound(from):
            try c.encode(from, forKey: .offset)
        case let .byOpened(query, offset, limit, reverse):
            try c.encode(query, forKey: .query)
            try c.encode(offset, forKey: .offset)
            try c.encode(limit, forKey: .limit)
            try c.encode(reverse, forKey: .reverse)
        case let .waitChange(since):
            try c.encode(Int(clamping: since), forKey: .offset)
        case let .fileTimes(paths):
            try c.encode(paths, forKey: .paths)
        case let .storage(path, limit):
            try c.encode(path, forKey: .path)
            try c.encode(limit, forKey: .limit)
        case let .background(paused):
            try c.encode(paused, forKey: .paused)
        case .ping, .status, .refresh, .roots, .shutdown, .drives,
             .dupesStop, .dupesFound, .junkStop, .checksumProgress, .checksumStop:
            break
        }
    }
}

/// Result order for `search`.
public enum SortKey: String, Codable, Sendable, CaseIterable {
    case relevance, name, size, modified, created, kind, opened
}

/// Character range (Unicode scalars) in the query as typed.
public struct Span: Codable, Equatable, Sendable {
    public var start: Int
    public var end: Int
}

/// A failed request (`{"ok":false,"error":{...}}`). Query errors keep their
/// position and suggestion so the UI can underline the exact spot (§8.1).
public struct RemoteError: Codable, Equatable, Sendable, Error {
    public var message: String
    public var span: Span?
    public var suggestion: String?
    /// Machine-readable kind: `unsupported`, `drive_locked`, `bad_request`…
    public var code: String?
}

extension KeyedDecodingContainer {
    /// The value, or `fallback` when the key is missing or `null`.
    func value<T: Decodable>(_ key: Key, or fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }
}

/// The result types, as laserdot-core serializes them.
public enum Wire {
    /// `status`: what the daemon says about itself (also the privacy audit).
    public struct Status: Decodable, Sendable {
        public var protocolVersion: Int
        public var version: String
        public var pid: Int
        /// The OS refuses the daemon network access (spec §7.1).
        public var networkDenied: Bool
        /// FsEvents, Inotify, Poll or None.
        public var watcher: String
        public var db: String
        public var entries: UInt64
        /// A folder being indexed now (newer daemons).
        public var indexing: IndexProgress?
        /// The watcher's hourly comparison with the disk (newer daemons).
        public var catchUp: CatchUp?
        /// The duplicate scan running now (newer daemons).
        public var dupes: DupeProgress?
        /// Moves whenever an index changed (Laserdot+): search again.
        public var changes: UInt64 = 0

        enum CodingKeys: String, CodingKey {
            case protocolVersion = "protocol", version, pid, networkDenied = "network_denied", watcher, db, entries, indexing
            case catchUp = "catch_up", dupes, changes
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            protocolVersion = try c.value(.protocolVersion, or: 0)
            version = try c.value(.version, or: "")
            pid = try c.value(.pid, or: 0)
            networkDenied = try c.value(.networkDenied, or: false)
            watcher = try c.value(.watcher, or: "")
            db = try c.value(.db, or: "")
            entries = try c.value(.entries, or: 0)
            indexing = try c.decodeIfPresent(IndexProgress.self, forKey: .indexing)
            catchUp = try c.decodeIfPresent(CatchUp.self, forKey: .catchUp)
            dupes = try c.decodeIfPresent(DupeProgress.self, forKey: .dupes)
            changes = try c.value(.changes, or: 0)
        }
    }

    /// `status.dupes`: how far a duplicate scan has got. Phase: listing,
    /// quick, full, images, videos or saving; Done of Total files.
    public struct DupeProgress: Decodable, Sendable, Equatable {
        public var phase: String
        public var done: UInt64
        public var total: UInt64
        /// The file it started reading last (newer daemons).
        public var current: String?
    }

    /// `status.catch_up`: when the indexed folders were last compared with
    /// the disk, and what the events had missed.
    public struct CatchUp: Decodable, Sendable, Equatable {
        public var lastCatchUp: Int64
        public var missed: UInt64
        public var restarts: UInt64

        enum CodingKeys: String, CodingKey {
            case lastCatchUp = "last_catch_up", missed, restarts
        }
    }

    /// `status.indexing`: phase "scanning" (total unknown) or "saving".
    public struct IndexProgress: Decodable, Sendable, Equatable {
        public var root: String
        public var phase: String
        public var done: UInt64
        public var total: UInt64
    }

    /// Compact media facts for a result row (spec §10.3).
    public struct MediaSummary: Decodable, Sendable {
        public var durationMs: UInt64?
        public var bitrate: UInt64?
        public var fps: Double?
        public var videoCodec: String?
        public var hdr: [String]
        /// One entry per audio track: `ac3 5.1 ar`.
        public var audio: [String]
        public var subtitles: [String]

        enum CodingKeys: String, CodingKey {
            case durationMs = "duration_ms", bitrate, fps, videoCodec = "video_codec", hdr, audio, subtitles
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            durationMs = try c.decodeIfPresent(UInt64.self, forKey: .durationMs)
            bitrate = try c.decodeIfPresent(UInt64.self, forKey: .bitrate)
            fps = try c.decodeIfPresent(Double.self, forKey: .fps)
            videoCodec = try c.decodeIfPresent(String.self, forKey: .videoCodec)
            hdr = try c.value(.hdr, or: [])
            audio = try c.value(.audio, or: [])
            subtitles = try c.value(.subtitles, or: [])
        }
    }

    public struct Hit: Decodable, Sendable {
        public var path: String
        public var name: String
        public var kind: String
        public var isDir: Bool
        public var size: UInt64
        /// Unix seconds.
        public var modified: Int64
        public var created: Int64
        public var width: UInt32?
        public var height: UInt32?
        /// Matched only through a typo alternative.
        public var typo: Bool
        public var media: MediaSummary?
        /// The removable drive it is on (`nil` = this Mac's own index).
        public var volume: String?
        /// Last opened from Laserdot (Unix seconds; 0 never).
        public var opened: Int64
        /// The letters of the name the search matched: [start, end) in
        /// Unicode scalars.
        public var match: [[Int]]
        /// The detail it was found by, when its name does not say it.
        public var why: Why?

        enum CodingKeys: String, CodingKey {
            case path, name, kind, isDir = "is_dir", size, modified, created, width, height, typo, media, volume
            case opened, match, why
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            path = try c.decode(String.self, forKey: .path)
            name = try c.value(.name, or: (path as NSString).lastPathComponent)
            kind = try c.value(.kind, or: "other")
            isDir = try c.value(.isDir, or: false)
            size = try c.value(.size, or: 0)
            modified = try c.value(.modified, or: 0)
            created = try c.value(.created, or: 0)
            width = try c.decodeIfPresent(UInt32.self, forKey: .width)
            height = try c.decodeIfPresent(UInt32.self, forKey: .height)
            typo = try c.value(.typo, or: false)
            media = try c.decodeIfPresent(MediaSummary.self, forKey: .media)
            volume = try c.decodeIfPresent(String.self, forKey: .volume)
            opened = try c.value(.opened, or: 0)
            match = try c.value(.match, or: [])
            why = try c.decodeIfPresent(Why.self, forKey: .why)
        }
    }

    /// The detail a result was found by: the field's filter key (artist,
    /// camera…) and its value, lower-cased as the index keeps it.
    public struct Why: Decodable, Sendable, Hashable {
        public var field: String
        public var value: String
    }

    /// One way out of a search that found nothing.
    public struct Relax: Decodable, Sendable, Hashable {
        public var removed: String
        public var query: String
        public var count: UInt64
    }

    /// Something to put in the search box: replace [start, end) (Unicode
    /// scalars) of the query with `insert`.
    public struct Suggestion: Decodable, Sendable, Hashable {
        public var label: String
        public var detail: String
        public var insert: String
        public var start: Int
        public var end: Int
        public var count: UInt64
    }

    /// `compare`: places a and b ("local" or a drive's name), the files
    /// `scope` finds, which list (`only_a`, `only_b`, `both`) and how long.
    public struct CompareRequest: Encodable, Sendable {
        public var a: String
        public var b: String
        public var scope: String
        public var mode: String
        public var limit: Int
        public init(a: String, b: String, scope: String, mode: String, limit: Int) {
            self.a = a
            self.b = b
            self.scope = scope
            self.mode = mode
            self.limit = limit
        }
    }

    /// Two places compared: counts and one side's files for the mode.
    public struct Comparison: Decodable, Sendable {
        public var onlyA: UInt64
        public var onlyB: UInt64
        public var both: UInt64
        public var bytes: UInt64
        public var files: [Hit]

        enum CodingKeys: String, CodingKey {
            case onlyA = "only_a", onlyB = "only_b", both, bytes, files
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            onlyA = try c.value(.onlyA, or: 0)
            onlyB = try c.value(.onlyB, or: 0)
            both = try c.value(.both, or: 0)
            bytes = try c.value(.bytes, or: 0)
            files = try c.value(.files, or: [])
        }
    }

    /// A non-fatal note, e.g. an unknown filter key treated as a word.
    public struct Warning: Decodable, Sendable {
        public var message: String
        public var span: Span?
        public var suggestion: String?
    }

    public struct SearchResults: Decodable, Sendable {
        /// Total matches (all pages).
        public var total: UInt64
        public var hits: [Hit]
        public var typoFallback: Bool
        public var warnings: [Warning]
        public var elapsedUs: UInt64
        /// Last-opened order: how many matches are in it (0: all).
        public var orderedUpTo: UInt64

        enum CodingKeys: String, CodingKey {
            case total, hits, typoFallback = "typo_fallback", warnings, elapsedUs = "elapsed_us", orderedUpTo = "ordered_up_to"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            total = try c.value(.total, or: 0)
            hits = try c.value(.hits, or: [])
            typoFallback = try c.value(.typoFallback, or: false)
            warnings = try c.value(.warnings, or: [])
            elapsedUs = try c.value(.elapsedUs, or: 0)
            orderedUpTo = try c.value(.orderedUpTo, or: 0)
        }
    }

    /// `index`, `drive_index`, `drive_rebuild`.
    public struct IndexStats: Decodable, Sendable {
        public var root: String
        public var files: UInt64
        public var folders: UInt64
        public var probed: UInt64
        public var scanErrors: UInt64
        /// A refresh of an indexed folder rather than a first index.
        public var incremental: Bool
        public var added: UInt64
        public var removed: UInt64
        public var renamed: UInt64
        public var modified: UInt64

        enum CodingKeys: String, CodingKey {
            case root, files, folders, probed, scanErrors = "scan_errors", incremental, added, removed, renamed, modified
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            root = try c.value(.root, or: "")
            files = try c.value(.files, or: 0)
            folders = try c.value(.folders, or: 0)
            probed = try c.value(.probed, or: 0)
            scanErrors = try c.value(.scanErrors, or: 0)
            incremental = try c.value(.incremental, or: false)
            added = try c.value(.added, or: 0)
            removed = try c.value(.removed, or: 0)
            renamed = try c.value(.renamed, or: 0)
            modified = try c.value(.modified, or: 0)
        }
    }

    /// `refresh`.
    public struct UpdateStats: Decodable, Sendable {
        public var added: UInt64
        public var removed: UInt64
        public var renamed: UInt64
        public var modified: UInt64
        public var ms: UInt64

        enum CodingKeys: String, CodingKey { case added, removed, renamed, modified, ms }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            added = try c.value(.added, or: 0)
            removed = try c.value(.removed, or: 0)
            renamed = try c.value(.renamed, or: 0)
            modified = try c.value(.modified, or: 0)
            ms = try c.value(.ms, or: 0)
        }
    }

    /// `roots`: one indexed folder.
    public struct RootInfo: Decodable, Sendable {
        public var path: String
        public var offline: Bool
        /// The first full index finished.
        public var complete: Bool

        enum CodingKeys: String, CodingKey { case path, offline, complete }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            path = try c.decode(String.self, forKey: .path)
            offline = try c.value(.offline, or: false)
            complete = try c.value(.complete, or: true)
        }
    }

}
