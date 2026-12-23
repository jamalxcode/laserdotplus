import Foundation
@testable import LaserdotKit
import XCTest

/// The Swift side end to end: Swift client → Unix socket → Go laserdotd.
/// Features the daemon does not have yet (it answers `unsupported`) are
/// skipped, not failed.
final class EngineTests: XCTestCase {
    /// The daemons these tests start (they inherit the environment) leave
    /// this Mac's plugged-in drives alone, so their files stay out of the
    /// results when the tests run on a real Mac.
    override class func setUp() {
        super.setUp()
        setenv("LASERDOT_NO_DRIVES", "1", 1)
    }

    /// The daemon built by scripts/build-go.sh.
    private var daemonPath: String {
        if let p = ProcessInfo.processInfo.environment["LASERDOTD"], !p.isEmpty { return p }
        let here = URL(fileURLWithPath: #filePath)
        return here.deletingLastPathComponent().appendingPathComponent("../../build/go/laserdotd").standardized.path
    }

    /// `body`'s result, or nil when the daemon answers `unsupported`.
    private func ifSupported<T>(_ what: String, _ body: () throws -> T) throws -> T? {
        do {
            return try body()
        } catch let e where e.isUnsupported {
            print("skipping \(what): laserdotd answers unsupported")
            return nil
        }
    }

    /// A request as it goes on the wire, keys sorted.
    private func wire(_ request: DaemonRequest) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try e.encode(request), as: UTF8.self)
    }

    /// The same socket as Go `ipc.SocketFor`, so the app and the
    /// daemon meet.
    func testSocketPathMatchesTheGoDaemon() throws {
        XCTAssertEqual(
            Paths.socket(forDb: "/Users/me/Library/Application Support/laserdot/index.db"),
            "/Users/me/Library/Application Support/laserdot/laserdotd.sock")
        let long = "/Volumes/archive/" + String(repeating: "nested-folder/", count: 8) + "index.db"
        let socket = Paths.socket(forDb: long) // creates the short folder
        let tmp = try XCTUnwrap(realpath("/tmp/laserdot-\(getuid())", nil))
        defer { free(tmp) }
        // FNV-1a-64 of the path, as computed by the Go daemon.
        XCTAssertEqual(socket, String(cString: tmp) + "/2bc2c428908e14f9.sock")
        XCTAssertEqual(Paths.fnv1a64("/tmp/فاتورة/index.db"), 0xecb7_cf91_18ae_f441)
    }

    /// Requests are encoded as the Rust `Request` enum (serde, `tag = "op"`,
    /// snake_case), which the Go daemon reads too.
    func testRequestsUseTheRustWireFormat() throws {
        XCTAssertEqual(try wire(.ping), #"{"op":"ping"}"#)
        XCTAssertEqual(
            try wire(.search(query: "a/b", sort: .size, reverse: true, offset: 5, limit: 7, typo: false)),
            #"{"limit":7,"offset":5,"op":"search","query":"a/b","reverse":true,"sort":"size","typo":false}"#)
        XCTAssertEqual(try wire(.index(path: "/x")), #"{"op":"index","path":"/x"}"#)
        XCTAssertEqual(
            try wire(.driveIndex(mount: "/Volumes/A", passphrase: nil)), #"{"mount":"/Volumes/A","op":"drive_index"}"#)
        XCTAssertEqual(
            try wire(.driveAttach(mount: "/Volumes/A", passphrase: "pw")),
            #"{"mount":"/Volumes/A","op":"drive_attach","passphrase":"pw"}"#)
        let item = Wire.CleanupItem(path: "/a", size: 3, modified: 9)
        let plan = Wire.CleanupRequest(groups: [Wire.CleanupGroup(keep: [item], remove: [])], dest: .folder("/f"))
        XCTAssertEqual(
            try wire(.cleanupPlan(request: plan)),
            #"{"op":"cleanup_plan","request":{"dest":{"folder":"/f","to":"folder"},"groups":[{"keep":[{"modified":9,"path":"/a","size":3}],"remove":[]}]}}"#)
        // Exact groups compare contents; each file says which it was (0.1.43).
        let exact = Wire.CleanupRequest(
            groups: [Wire.CleanupGroup(keep: [Wire.CleanupItem(path: "/a", size: 3, modified: 9, inode: 7)], remove: [], exact: true)],
            dest: .trash, check: "full")
        XCTAssertEqual(
            try wire(.cleanupPlan(request: exact)),
            #"{"op":"cleanup_plan","request":{"check":"full","dest":{"to":"trash"},"groups":[{"exact":true,"keep":[{"inode":7,"modified":9,"path":"/a","size":3}],"remove":[]}]}}"#)
        XCTAssertEqual(
            try wire(.dupes(options: Wire.DupeOptions(scope: "kind:video", images: false, videos: false))),
            #"{"op":"dupes","options":{"duration_tolerance_ms":2000,"exact":true,"image_distance":7,"images":false,"min_size":1,"scope":"kind:video","video_distance":12,"videos":false}}"#)
        // Search help (0.1.36).
        XCTAssertEqual(try wire(.relax(query: "a b", keep: ["-kind:folder"])), #"{"op":"relax","paths":["-kind:folder"],"query":"a b"}"#)
        XCTAssertEqual(try wire(.suggest(query: "res:4", cursor: 5, place: "")), #"{"cursor":5,"op":"suggest","place":"","query":"res:4"}"#)
        XCTAssertEqual(try wire(.similar(path: "/a")), #"{"op":"similar","path":"/a"}"#)
        XCTAssertEqual(
            try wire(.compare(request: Wire.CompareRequest(a: "local", b: "Archive", scope: "", mode: "only_a", limit: 9))),
            #"{"op":"compare","request":{"a":"local","b":"Archive","limit":9,"mode":"only_a","scope":""}}"#)
        // Browsing (0.1.37).
        XCTAssertEqual(try wire(.groups(query: "kind:video", by: "month", per: 24)), #"{"by":"month","limit":24,"op":"groups","query":"kind:video"}"#)
        XCTAssertEqual(try wire(.folderSummary(path: "/a")), #"{"op":"folder_summary","path":"/a"}"#)
        XCTAssertEqual(try wire(.odd(place: "local")), #"{"op":"odd","place":"local"}"#)
        XCTAssertEqual(try wire(.related(path: "/a")), #"{"op":"related","path":"/a"}"#)
        XCTAssertEqual(try wire(.looksLike(path: "/a", place: "")), #"{"op":"looks_like","path":"/a","place":""}"#)
        // Exploring (0.1.38).
        XCTAssertEqual(try wire(.histogram(query: "kind:video", field: "fsize")), #"{"by":"fsize","op":"histogram","query":"kind:video"}"#)
        XCTAssertEqual(try wire(.common(paths: ["/a", "/b"])), #"{"op":"common","paths":["/a","/b"]}"#)
        XCTAssertEqual(try wire(.similarBy(path: "/a", by: "name")), #"{"by":"name","op":"similar","path":"/a"}"#)
    }

    /// Results in the Rust shapes decode (serde's tagged enums included).
    func testResultsInTheRustShapesDecode() throws {
        let d = JSONDecoder()
        let drive = try d.decode(Wire.DriveInfo.self, from: Data("""
            {"id":null,"name":"Archive","mount":"/Volumes/Archive","fs_type":"apfs","read_only":false,
             "total_bytes":10,"free_bytes":4,"state":{"state":"unreadable","detail":"damaged"},"on_drive":true,
             "index_path":null,"index_bytes":0,"encrypted":false,"entries":0,"complete":false,"last_scan":null}
            """.utf8))
        XCTAssertEqual(drive.state.state, "unreadable")
        XCTAssertEqual(drive.state.detail, "damaged")
        let plan = try d.decode(Wire.CleanupPlan.self, from: Data("""
            {"moves":[{"from":"/a","to":null,"size":3}],"bytes":3,"skipped":[]}
            """.utf8))
        XCTAssertEqual(plan.moves.first?.from, "/a")
        // An empty list may arrive as null.
        let results = try d.decode(Wire.SearchResults.self, from: Data("""
            {"total":0,"hits":null,"typo_fallback":false,"warnings":null,"elapsed_us":12}
            """.utf8))
        XCTAssertTrue(results.hits.isEmpty)
        // A hit says which letters matched and which detail found it.
        let hit = Hit(try d.decode(Wire.Hit.self, from: Data("""
            {"path":"/m/song.mp3","name":"song.mp3","kind":"audio","size":1,"modified":0,"is_dir":false,"score":0,
             "typo":false,"match":[[0,4]],"why":{"field":"artist","value":"fairouz"}}
            """.utf8)))
        XCTAssertEqual(hit.match, [0 ..< 4])
        XCTAssertEqual(hit.whyField, "artist")
        XCTAssertEqual(hit.whyValue, "fairouz")
        // An odd one out: the file, and why.
        let odd = try d.decode(Wire.Tagged.self, from: Data("""
            {"path":"/p/clip.mp4","name":"clip.mp4","kind":"video","size":1,"modified":0,"is_dir":false,"score":0,
             "typo":false,"reason":"kind","detail":"image","own":"video"}
            """.utf8))
        XCTAssertEqual(odd.hit.name, "clip.mp4")
        XCTAssertEqual(odd.reason, "kind")
        XCTAssertEqual(odd.detail, "image")
        // A detail that finds files like it.
        let row = try d.decode(DetailRow.self, from: Data(#"{"key":"video.codec","value":"H.264","filter":"codec:h264"}"#.utf8))
        XCTAssertEqual(row.filter, "codec:h264")
        // A range slider's bars.
        let h = try d.decode(Histogram.self, from: Data("""
            {"field":"fsize","total":3,"bins":[{"lo":"1mb","hi":"2mb","lo_text":"1 MB","hi_text":"2 MB","count":3}]}
            """.utf8))
        XCTAssertEqual(h.bins.first?.loText, "1 MB")
        XCTAssertEqual(h.total, 3)
    }

    func testWithoutADaemonTheEngineReportsUnavailable() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("laserdot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let engine = Engine(dbPath: tmp.appendingPathComponent("index.db").path, daemonPath: nil)
        XCTAssertFalse(engine.status().running)
        XCTAssertThrowsError(try engine.search(query: "x")) { error in
            guard case .unavailable? = error as? LaserdotError else { return XCTFail("got \(error)") }
        }
    }

    /// A daemon left running by an older Laserdot (after an update or a
    /// force quit) is replaced by the bundled one; a current one is kept.
    func testStaleDaemonIsReplaced() throws {
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: daemonPath), "no laserdotd at \(daemonPath)")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("laserdot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let db = tmp.appendingPathComponent("data/index.db").path
        func daemon(_ e: Engine) throws -> Wire.Status {
            let c = try XCTUnwrap(DaemonClient.connectLive(socketPath: e.socketPath))
            return try c.call(.status, as: Wire.Status.self)
        }
        let first = Engine(dbPath: db, daemonPath: daemonPath)
        try first.connect()
        defer { first.shutdown() }
        let old = try daemon(first)

        let same = Engine(dbPath: db, daemonPath: daemonPath, expectedVersion: old.version)
        try same.connect()
        XCTAssertEqual(try daemon(same).pid, old.pid, "a daemon of the same version is kept")

        let newer = Engine(dbPath: db, daemonPath: daemonPath, expectedVersion: old.version + "-newer")
        try newer.connect()
        defer { newer.shutdown() }
        XCTAssertNotEqual(try daemon(newer).pid, old.pid, "a daemon of another version is replaced")
    }

    func testSearchThroughTheDaemon() throws {
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: daemonPath), "no laserdotd at \(daemonPath)")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("laserdot-\(UUID().uuidString)")
        let lib = tmp.appendingPathComponent("lib")
        try FileManager.default.createDirectory(at: lib, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: lib.appendingPathComponent("invoice-march.pdf"))
        try Data("txt".utf8).write(to: lib.appendingPathComponent("فاتورة ٢٠٢٤.txt"))
        defer { try? FileManager.default.removeItem(at: tmp) }

        let engine = Engine(dbPath: tmp.appendingPathComponent("data/index.db").path, daemonPath: daemonPath)
        let status = try engine.connect()
        defer { engine.shutdown() }
        XCTAssertTrue(status.running)
        XCTAssertEqual(status.protocolVersion, 5)
        XCTAssertTrue(status.networkDenied, "laserdotd must run with network access denied by macOS")

        try engine.index(path: lib.path)
        XCTAssertTrue(engine.status().folders.contains { $0.hasSuffix("/lib") })
        XCTAssertEqual(try engine.search(query: "invoice march", limit: 10).hits.map(\.name), ["invoice-march.pdf"])
        XCTAssertEqual(try engine.search(query: "فاتوره 2024", limit: 10).total, 1)
        // Search help: the matched letters, a way out of nothing found,
        // suggestions while typing, files like this one.
        XCTAssertEqual(try engine.search(query: "march", limit: 10).hits.first?.match, [8 ..< 13])
        XCTAssertEqual(engine.relax(query: "invoice kind:video", keep: []).first?.removed, "kind:video")
        XCTAssertTrue(engine.suggestions(query: "kind:doc", cursor: 8, place: "").contains { $0.insert == "kind:document" })
        // The path as the engine spells it (/var is /private/var on macOS).
        let pdf = try XCTUnwrap(try engine.search(query: "invoice", limit: 1).hits.first?.path)
        XCTAssertNotNil(engine.similar(path: pdf))
        // Browsing: groups, a folder's summary, related files, odd ones out.
        let groups = try engine.groups(query: "kind:document", by: "ext", per: 5)
        XCTAssertEqual(Set(groups.map(\.label)), ["pdf", "txt"])
        XCTAssertEqual(groups.reduce(0) { $0 + $1.count }, 2)
        let folder = (pdf as NSString).deletingLastPathComponent
        XCTAssertEqual(engine.folderSummary(path: folder)?.files, 2)
        XCTAssertNotNil(try engine.oddOnesOut(place: ""))
        _ = engine.related(path: pdf)
        // Exploring: bars, what files share, Similar by name.
        XCTAssertEqual(engine.histogram(query: "", field: "fsize")?.total, 2)
        let shared = try engine.common(paths: try engine.search(query: "kind:document", limit: 10).hits.map(\.path))
        XCTAssertTrue(shared.contains { $0.field == "kind" && $0.value == "document" })
        XCTAssertEqual(try engine.similar(path: pdf, by: "name"), "invoice march")
        XCTAssertThrowsError(try engine.similar(path: pdf, by: "length"))
        // Sorting is the daemon's.
        let byName = try engine.search(query: "kind:document", limit: 10, sort: .name)
        XCTAssertEqual(byName.hits.map(\.name), ["invoice-march.pdf", "فاتورة ٢٠٢٤.txt"])
        let reversed = try engine.search(query: "kind:document", limit: 10, sort: .name, reverse: true)
        XCTAssertEqual(reversed.hits.map(\.name), ["فاتورة ٢٠٢٤.txt", "invoice-march.pdf"])

        // A bad query comes back positioned, with a fix (spec §8.1).
        XCTAssertThrowsError(try engine.search(query: "res:4l", limit: 10)) { error in
            guard case let .query(_, start, end, suggestion)? = error as? LaserdotError else {
                return XCTFail("expected a query error, got \(error)")
            }
            XCTAssertEqual(start, 4)
            XCTAssertEqual(end, 6)
            XCTAssertEqual(suggestion, "res:4k")
        }

        // Drives (spec §9): the list comes back and its states are known.
        if let drives = try ifSupported("drives", { try engine.drives() }) {
            let known: Set<String> = ["unindexed", "attached", "detached", "opening", "locked", "unreadable"]
            for d in drives {
                XCTAssertTrue(known.contains(d.state), "unknown drive state \(d.state)")
            }
        }

        // Duplicates (spec §4): an identical copy is found and recommended
        // for removal; the dry run moves nothing.
        try Data("pdf".utf8).write(to: lib.appendingPathComponent("invoice-march copy.pdf"))
        try engine.index(path: lib.path)
        if let dupes = try ifSupported("dupes", { try engine.findDuplicates(scope: "", exactOnly: true) }) {
            XCTAssertEqual(dupes.groups.count, 1)
            XCTAssertEqual(dupes.groups.first?.files.filter(\.keep).count, 1)
            let sets = dupes.groups.map { g in CleanupSet(keep: g.files.filter(\.keep), remove: g.files.filter { !$0.keep }) }
            if let preview = try ifSupported("cleanup_plan", { try engine.cleanupPreview(sets: sets, folder: tmp.path) }) {
                XCTAssertEqual(preview.files, 1)
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: lib.appendingPathComponent("invoice-march copy.pdf").path))
        }

        // An unsupported op is remembered; the connection keeps working.
        if !engine.supports("drives") {
            XCTAssertThrowsError(try engine.drives()) { XCTAssertTrue($0.isUnsupported) }
        }
        XCTAssertEqual(try engine.search(query: "invoice march", limit: 10).total, 2)
    }
}
