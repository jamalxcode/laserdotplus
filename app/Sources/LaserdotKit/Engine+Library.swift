import Foundation

/// Drives, the indexed folders and duplicates (the engine's calls beyond
/// searching).
extension Engine {
    // MARK: drives (spec §9)

    public func drives() throws -> [Drive] {
        try drivesCall(.drives, as: [Wire.DriveInfo].self).map { d in
            Drive(
                id: d.id, name: d.name, mount: d.mount, state: d.state.state, detail: d.state.detail, readOnly: d.readOnly,
                encrypted: d.encrypted, onDrive: d.onDrive, complete: d.complete, entries: d.entries,
                totalBytes: d.totalBytes, freeBytes: d.freeBytes, indexBytes: d.indexBytes, indexing: d.indexing,
                fsType: d.fsType, lastScan: d.lastScan)
        }
    }

    /// Index a drive; a passphrase encrypts the index. Returns a summary.
    @discardableResult
    public func driveIndex(mount: String, passphrase: String?) throws -> String {
        // A big drive takes a while: a connection of its own, no time limit,
        // never sent twice (searches go on meanwhile).
        let s = try longCall(longJobConnection(), .driveIndex(mount: mount, passphrase: passphrase), as: Wire.IndexStats.self)
        return "\(s.files) files, \(s.folders) folders"
    }

    /// Attach an encrypted drive index with its passphrase.
    public func driveUnlock(mount: String, passphrase: String) throws {
        _ = try call(.driveAttach(mount: mount, passphrase: passphrase), as: Wire.DriveInfo.self)
    }

    /// Search an indexed drive again (after "Stop Searching").
    public func driveAttach(mount: String) throws {
        // A connection of its own: opening a big index takes a while, and the
        // shared line (status, every few seconds) must not wait behind it.
        _ = try longCall(longJobConnection(), .driveAttach(mount: mount, passphrase: nil), as: Wire.DriveInfo.self)
    }

    @discardableResult
    public func driveDelete(mount: String) throws -> Bool {
        try call(.driveDelete(mount: mount), as: Bool.self)
    }

    public func driveEject(mount: String) throws {
        _ = try call(.driveEject(mount: mount), as: String.self)
    }

    // MARK: the indexed folders

    /// Look at every indexed folder again: deleted files leave the index,
    /// new and changed ones come in. Returns (added, removed).
    @discardableResult
    public func refresh() throws -> (added: UInt64, removed: UInt64) {
        let u = try longCall(longJobConnection(), .refresh, as: Wire.UpdateStats.self)
        return (u.added, u.removed)
    }

    /// What fills a folder ("" = the indexed folders), largest first.
    public func storage(path: String, limit: Int = 60) throws -> Wire.StorageReport {
        try call(.storage(path: path, limit: limit), as: Wire.StorageReport.self)
    }

    // MARK: duplicates (spec §4)

    /// Find duplicates among files matching `scope` (empty: everything).
    /// How far the running duplicate scan has got (nil: none, or an older
    /// daemon). The scan has a connection of its own, so this answers.
    public func dupeProgress() -> Wire.DupeProgress? {
        (try? call(.status, as: Wire.Status.self))?.dupes
    }

    /// Stop the running duplicate scan early. findDuplicates then returns
    /// what it found so far; what it read is kept for the next scan.
    @discardableResult
    public func stopDuplicates() -> Bool {
        (try? call(.dupesStop, as: Bool.self)) ?? false
    }

    static func group(_ g: Wire.DupeGroup) -> DuplicateGroup {
        DuplicateGroup(
            kind: g.kind,
            files: g.members.map {
                DuplicateFile(
                    path: $0.path, size: $0.size, modified: $0.modified, volume: $0.volume,
                    summary: $0.summary, keep: $0.keep, bpp: $0.bpp, timed: $0.durationMs != nil, inode: $0.inode)
            },
            reclaimable: g.reclaimable)
    }

    /// The groups the running scan has found so far (shown while it goes on;
    /// empty from an older daemon).
    public func dupesFound() -> [DuplicateGroup] {
        guard let g = try? call(.dupesFound, as: [Wire.DupeGroup]?.self) else { return [] }
        return (g ?? []).map(Self.group)
    }

    public func findDuplicates(scope: String, exactOnly: Bool) throws -> DuplicateReport {
        let request = DaemonRequest.dupes(options: Wire.DupeOptions(scope: scope, images: !exactOnly, videos: !exactOnly))
        // A scan can take minutes: use a connection of its own so searches
        // on the shared one are not held up.
        let r: Wire.DupeReport
        if supports(request.op), let own = DaemonClient.connectLive(socketPath: socketPath) {
            // No time limit: on big drives reading same-size files whole can
            // take far longer than ten minutes (the window shows progress).
            // If laserdotd stops, the connection closes and this returns.
            own.setTimeout(0)
            do {
                r = try own.call(request, as: Wire.DupeReport.self)
            } catch DaemonClientError.remote(let e) {
                let err = LaserdotError(e)
                if case .unsupported = err { markUnsupported(request.op) }
                throw err
            } catch {
                throw LaserdotError.unavailable("\(error)")
            }
        } else {
            r = try call(request, as: Wire.DupeReport.self)
        }
        return DuplicateReport(
            groups: r.groups.map(Self.group),
            reclaimable: r.reclaimable, filesChecked: r.files, filesRead: r.read, unreadable: r.unreadable,
            videoDecoder: r.videoDecoder, elapsedMs: r.ms, stopped: r.stopped)
    }

    /// Groups per cleanup request: tens of thousands of duplicates go in
    /// batches (each request stays small, and the window can show progress).
    public static let cleanupBatch = 500

    /// Dry run: what would move (`folder` = `nil`: to the Trash). `check`:
    /// how exact copies are compared with the kept copy — "quick" (start,
    /// middle and end) or "full" (every byte, right before they move).
    /// `progress` gets files checked so far and in all.
    public func cleanupPreview(sets: [CleanupSet], folder: String?, check: String? = nil,
                               progress: ((Int, Int) -> Void)? = nil) throws -> CleanupPreview {
        var out = CleanupPreview(files: 0, bytes: 0, skipped: [])
        let total = sets.reduce(0) { $0 + $1.remove.count }
        var done = 0
        let line = longJobConnection()
        for start in stride(from: 0, to: sets.count, by: Self.cleanupBatch) {
            let batch = Array(sets[start..<min(sets.count, start + Self.cleanupBatch)])
            let p = try longCall(line, .cleanupPlan(request: cleanupRequest(batch, folder, check)), as: Wire.CleanupPlan.self)
            out.files += p.moves.count
            out.bytes += p.bytes
            out.skipped += p.skipped
            out.paths += p.moves.map(\.from)
            done += batch.reduce(0) { $0 + $1.remove.count }
            progress?(done, total)
        }
        return out
    }

    /// A connection of its own for a long job, with no time limit (nil: use
    /// the shared one). Searches on the shared connection go on meanwhile.
    func longJobConnection() -> DaemonClient? {
        guard let c = DaemonClient.connectLive(socketPath: socketPath) else { return nil }
        c.setTimeout(0)
        return c
    }

    /// One call on a long job's connection (or the shared one). It is never
    /// sent twice: a broken connection is an error, not a retry.
    func longCall<T: Decodable>(_ own: DaemonClient?, _ request: DaemonRequest, as type: T.Type) throws -> T {
        guard let own else { return try call(request, as: type) }
        do {
            return try own.call(request, as: type)
        } catch DaemonClientError.remote(let e) {
            let err = LaserdotError(e)
            if case .unsupported = err { markUnsupported(request.op) }
            throw err
        } catch {
            throw LaserdotError.unavailable("\(error)")
        }
    }

    private func cleanupRequest(_ sets: [CleanupSet], _ folder: String?, _ check: String?) -> Wire.CleanupRequest {
        let item = { (f: DuplicateFile) in
            Wire.CleanupItem(path: f.path, size: f.size, modified: f.modified, inode: f.inode == 0 ? nil : f.inode)
        }
        return Wire.CleanupRequest(
            groups: sets.map { Wire.CleanupGroup(keep: $0.keep.map(item), remove: $0.remove.map(item), exact: $0.exact ? true : nil) },
            dest: folder.map { Wire.CleanupDest.folder($0) } ?? Wire.CleanupDest.trash,
            check: check)
    }
}
