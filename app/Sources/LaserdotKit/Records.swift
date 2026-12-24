import Foundation

// MARK: records for the UI

public struct Hit: Hashable, Sendable {
    public var path: String
    public var name: String
    public var kind: String
    public var isDir: Bool
    public var size: UInt64
    /// Unix seconds.
    public var modified: Int64
    /// Birth time (Unix seconds; the modification time where unknown).
    public var created: Int64
    /// Last opened from Laserdot (Unix seconds; 0 never).
    public var opened: Int64
    /// Ready-to-show badges (spec §10.3): dimensions, video codec + HDR,
    /// first audio track, duration.
    public var badges: [String]
    public var typo: Bool
    /// The drive this result is on; `nil` for this Mac's index.
    public var volume: String?
    /// A video's or song's length from the index (ms), so a frame can be
    /// picked without asking the file first.
    public var durationMs: UInt64?
    /// The letters of the name the search matched (Unicode-scalar ranges),
    /// shown in bold.
    public var match: [Range<Int>] = []
    /// The detail it was found by when its name does not say it ("artist",
    /// "the beatles").
    public var whyField: String?
    public var whyValue: String?

    /// A file known only by its path (a Clean Up list's row, shown in the
    /// inspector); its dates come with its details.
    public init(path: String, kind: String, size: UInt64) {
        self.path = path
        name = (path as NSString).lastPathComponent
        self.kind = kind
        isDir = false
        self.size = size
        modified = 0
        created = 0
        opened = 0
        badges = []
        typo = false
        volume = nil
    }

    init(_ h: Wire.Hit) {
        var badges: [String] = []
        if let w = h.width, let hh = h.height { badges.append("\(w)×\(hh)") }
        if let m = h.media {
            if let v = m.videoCodec { badges.append(([v] + m.hdr).joined(separator: " ")) }
            if let a = m.audio.first { badges.append(m.audio.count > 1 ? "\(a) +\(m.audio.count - 1)" : a) }
            if let d = m.durationMs, d >= 1000 {
                let s = d / 1000
                badges.append(
                    s >= 3600
                        ? String(format: "%llu:%02llu:%02llu", s / 3600, s / 60 % 60, s % 60)
                        : String(format: "%llu:%02llu", s / 60, s % 60))
            }
        }
        path = h.path
        name = h.name
        kind = h.kind
        isDir = h.isDir
        size = h.size
        modified = h.modified
        created = h.created
        opened = h.opened
        self.badges = badges
        typo = h.typo
        volume = h.volume
        durationMs = h.media?.durationMs
        match = h.match.compactMap { r in r.count == 2 && r[0] < r[1] ? r[0]..<r[1] : nil }
        whyField = h.why?.field
        whyValue = h.why?.value
    }
}

/// Two places compared: how many files are only in A, only in B, in both,
/// and one side's files for the list asked (biggest first).
public struct Comparison: Sendable {
    public var onlyA: UInt64
    public var onlyB: UInt64
    public var both: UInt64
    /// The size of every file of the list asked (not only those sent).
    public var bytes: UInt64
    public var files: [Hit]
}

public struct Results: Sendable {
    public var total: UInt64
    public var hits: [Hit]
    public var elapsedMs: Double
    public var typoFallback: Bool
    /// Non-fatal notes, e.g. "`rez:` is not a filter".
    public var notes: [String]
    /// Last-opened order: how many matches are in that order (0: all); the
    /// rest follow in the usual order.
    public var orderedUpTo: UInt64 = 0
}

public struct DaemonStatus: Sendable {
    public var running: Bool
    public var version: String
    public var protocolVersion: Int
    /// The daemon runs with network access denied by the OS (spec §7.1).
    public var networkDenied: Bool
    public var watcher: String
    public var entries: UInt64
    public var folders: [String]
    /// A folder being indexed now, if the daemon reports it.
    public var indexing: Wire.IndexProgress? = nil
    /// The watcher's hourly catch-up (newer daemons).
    public var catchUp: Wire.CatchUp? = nil
    /// Moves whenever an index changed: files added, removed or moved (by
    /// Finder or anything else), drives come and gone.
    public var changes: UInt64 = 0

    static let down = DaemonStatus(
        running: false, version: "", protocolVersion: 0, networkDenied: false, watcher: "", entries: 0, folders: [])
}

/// One file in a duplicate group (spec §4).
public struct DuplicateFile: Hashable, Sendable {
    public var path: String
    public var size: UInt64
    /// Unix seconds.
    public var modified: Int64
    /// The drive it is on; `nil` for this Mac.
    public var volume: String?
    /// `3840×2160 · HDR · 0.12 bpp · 5.1`
    public var summary: String
    /// The recommended copy to keep.
    public var keep: Bool
    /// Bits per pixel (per frame for a video): how much detail was kept.
    public var bpp: Double? = nil
    /// A video or song (bpp is then per frame).
    public var timed: Bool = false
    /// Which file it was when scanned (0: not known).
    public var inode: UInt64 = 0
}

public struct DuplicateGroup: Sendable {
    /// `exact`, `similar_image` or `reencoded_video`.
    public var kind: String
    /// Best first.
    public var files: [DuplicateFile]
    public var reclaimable: UInt64

    public init(kind: String, files: [DuplicateFile], reclaimable: UInt64) {
        self.kind = kind
        self.files = files
        self.reclaimable = reclaimable
    }
}

public struct DuplicateReport: Sendable {
    public var groups: [DuplicateGroup]
    public var reclaimable: UInt64
    public var filesChecked: UInt64
    public var filesRead: UInt64
    public var unreadable: UInt64
    /// `nil`: re-encoded videos could not be compared here.
    public var videoDecoder: String?
    public var elapsedMs: UInt64
    /// The scan was stopped early: these are the duplicates found so far.
    public var stopped: Bool = false
}

/// A group as the user decided it: what stays, what goes.
public struct CleanupSet: Sendable {
    public var keep: [DuplicateFile]
    public var remove: [DuplicateFile]
    /// An exact group: the copies let go are compared byte for byte with a kept one.
    public var exact: Bool

    public init(keep: [DuplicateFile], remove: [DuplicateFile], exact: Bool = false) {
        self.keep = keep
        self.remove = remove
        self.exact = exact
    }
}

/// The dry run shown before anything moves (spec §4.4).
public struct CleanupPreview: Sendable {
    public var files: Int
    public var bytes: UInt64
    public var skipped: [String]
    /// The files that would move (each checked unchanged and not the kept copy).
    public var paths: [String] = []
}

/// A mounted drive for the Drives menu (spec §9.6).
public struct Drive: Hashable, Sendable {
    /// The drive's identity (its index's volume id), once it has an index.
    public var id: String?
    public var name: String
    public var mount: String
    /// `unindexed`, `attached`, `detached`, `locked` or `unreadable`.
    public var state: String
    /// Why the index is unreadable, when it is.
    public var detail: String?
    public var readOnly: Bool
    public var encrypted: Bool
    /// The index is on the drive (false: kept on this Mac).
    public var onDrive: Bool
    public var complete: Bool
    public var entries: UInt64
    public var totalBytes: UInt64
    public var freeBytes: UInt64
    public var indexBytes: UInt64
    /// A first index is running now (it can be stopped and continued).
    public var indexing: Bool = false
    /// "apfs", "exfat", "msdos"…
    public var fsType: String = ""
    /// When its files were last checked against the index (Unix seconds).
    public var lastScan: Int64? = nil
}

