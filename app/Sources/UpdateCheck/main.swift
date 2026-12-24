import Foundation

// laserdotplus-update-check: the only Laserdot+ code that uses the network
// (the owner asked for "a check for updates", then for it to "self update,
// not send me to a downloads page"). It speaks to GitHub only, in an
// ephemeral session (no cookies, no cache on disk), and sends nothing about
// the user or their files. The app and the engine have no network code (CI
// checks).
//
//   laserdotplus-update-check
//       asks which release is the latest (one HEAD request) and prints its
//       version ("0.1.4").
//   laserdotplus-update-check --install 0.1.4 --app /Applications/Laserdot+.app --pid 123
//       downloads that release's disk image from GitHub, checks the app in it
//       (same bundle, that version), copies it next to the old one and prints
//       "ready"; then waits for the running Laserdot+ (pid) to quit, puts the
//       old copy in the Trash, moves the new one into its place and opens it.

signal(SIGPIPE, SIG_IGN) // the app stops reading once it has quit

let repo = "https://github.com/jamalxcode/laserdotplus"

/// Temporary folders to remove before quitting: `exit` skips `defer`, so
/// they are removed here, on every way out.
var temporary: [URL] = []

func finish(_ code: Int32) -> Never {
    for t in temporary { try? FileManager.default.removeItem(at: t) }
    exit(code)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    finish(1)
}

func session(delegate: URLSessionTaskDelegate?) -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.urlCache = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 30
    config.httpAdditionalHeaders = ["User-Agent": "Laserdot+"]
    return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
}

/// Stops at the first redirect: its address names the latest release
/// (…/releases/tag/v0.1.2), so the release page itself is never downloaded.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    var location: String?
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        location = request.url?.absoluteString
        completionHandler(nil)
    }
}

/// A release file is served from GitHub's own file hosts: follow redirects
/// there and nowhere else.
final class GitHubOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let host = request.url?.host ?? ""
        let ok = request.url?.scheme == "https" && (host == "github.com" || host.hasSuffix(".githubusercontent.com"))
        completionHandler(ok ? request : nil)
    }
}

func latestVersion() -> String {
    let delegate = NoRedirect()
    var request = URLRequest(url: URL(string: repo + "/releases/latest")!)
    request.httpMethod = "HEAD"
    let done = DispatchSemaphore(value: 0)
    var failure: String?
    session(delegate: delegate).dataTask(with: request) { _, response, error in
        if let error { failure = error.localizedDescription }
        if delegate.location == nil, let http = response as? HTTPURLResponse {
            delegate.location = http.value(forHTTPHeaderField: "Location")
        }
        done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 20)
    guard let loc = delegate.location, let tag = loc.split(separator: "/").last, tag.hasPrefix("v") else {
        fail("no answer from GitHub: \(failure ?? "no release found")")
    }
    return String(tag.dropFirst())
}

@discardableResult
func run(_ tool: String, _ args: [String]) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return -1 }
    p.waitUntilExit()
    return p.terminationStatus
}

/// What a tool prints (stdout and stderr), and how it ended.
func output(_ tool: String, _ args: [String]) -> (status: Int32, text: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    guard (try? p.run()) != nil else { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// An app's signature: whether it is intact (every file it covers, every
/// program inside, both chips) and whose it is (its team; nil when signed
/// ad hoc).
func signature(_ app: URL) -> (intact: Bool, team: String?) {
    let intact = output("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--all-architectures", app.path]).status == 0
    let shown = output("/usr/bin/codesign", ["-dv", app.path]).text
    let team = shown.split(separator: "\n").first { $0.hasPrefix("TeamIdentifier=") }
        .map { String($0.dropFirst("TeamIdentifier=".count)) }
    return (intact, team == "not set" ? nil : team)
}

func info(_ app: URL, _ key: String) -> String? {
    NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?[key] as? String
}

func install(version: String, app: URL, pid: pid_t) -> Never {
    guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else { fail("bad version \(version)") }
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("laserdotplus-update-\(UUID().uuidString)")
    try? fm.createDirectory(at: work, withIntermediateDirectories: true)
    temporary.append(work) // the download and the opened disk image: removed on the way out

    // 1. The release's disk image, from GitHub.
    let dmgURL = URL(string: "\(repo)/releases/download/v\(version)/LaserdotPlus-\(version).dmg")!
    let dmg = work.appendingPathComponent("update.dmg")
    let done = DispatchSemaphore(value: 0)
    var failure = "no answer from GitHub"
    session(delegate: GitHubOnly()).downloadTask(with: dmgURL) { file, response, error in
        if let file, (response as? HTTPURLResponse)?.statusCode == 200 {
            do { try fm.moveItem(at: file, to: dmg); failure = "" } catch { failure = error.localizedDescription }
        } else if let error {
            failure = error.localizedDescription
        } else {
            failure = "GitHub answered \((response as? HTTPURLResponse)?.statusCode ?? 0)"
        }
        done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 600)
    guard failure.isEmpty else { fail("download failed: \(failure)") }

    // 2. The app inside it: the same app, that version.
    let mnt = work.appendingPathComponent("mnt")
    guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mnt.path, dmg.path]) == 0 else {
        fail("could not open the disk image")
    }
    let src = mnt.appendingPathComponent(app.lastPathComponent)
    let fresh = fm.fileExists(atPath: src.path) ? src : mnt.appendingPathComponent("Laserdot+.app")
    guard info(fresh, "CFBundleIdentifier") == info(app, "CFBundleIdentifier"),
          info(fresh, "CFBundleShortVersionString") == version else {
        run("/usr/bin/hdiutil", ["detach", "-force", mnt.path])
        fail("the disk image does not hold Laserdot+ \(version)")
    }
    // Its signature: intact (nothing in it changed since it was signed), and
    // from the same team as the copy running now when that one has a team
    // (a Developer ID): an update is never taken from anyone else.
    let now = signature(app), new = signature(fresh)
    guard new.intact else {
        run("/usr/bin/hdiutil", ["detach", "-force", mnt.path])
        fail("the new version's signature is broken: not installed")
    }
    if let team = now.team, new.team != team {
        run("/usr/bin/hdiutil", ["detach", "-force", mnt.path])
        fail("the new version is not signed by the same developer (\(new.team ?? "none")): not installed")
    }

    // 3. Copied next to the old app (same disk, so the swap is one rename).
    let staged = app.deletingLastPathComponent().appendingPathComponent(".Laserdot+ \(version).app")
    try? fm.removeItem(at: staged)
    guard run("/usr/bin/ditto", [fresh.path, staged.path]) == 0 else {
        run("/usr/bin/hdiutil", ["detach", "-force", mnt.path])
        fail("could not copy the new version next to \(app.deletingLastPathComponent().path)")
    }
    run("/usr/bin/hdiutil", ["detach", "-force", mnt.path])
    print("ready")
    fflush(stdout)

    // 4. Once Laserdot+ has quit: the old copy to the Trash, the new one in.
    for _ in 0..<600 where kill(pid, 0) == 0 { usleep(100_000) }
    // Never swapped under a running copy: still running after a minute, the
    // update stops here and the copy made is removed.
    guard kill(pid, 0) != 0 else {
        try? fm.removeItem(at: staged)
        fail("Laserdot+ did not quit: not installed (try again)")
    }
    // Where the old copy went: the Trash, or (if the Trash would not take
    // it) aside next to it, on the same disk — never in the temporary
    // folder, which is removed on the way out.
    var trashed: NSURL?
    var aside: URL?
    // The test of the swap (CI, ship-local.sh — on the owner's Mac too)
    // swaps a temporary copy: it never goes through the Trash (an app in the
    // Trash makes AppCleaner and the like pop up, at every test run).
    let testRun = ProcessInfo.processInfo.environment["LASERDOTPLUS_UPDATE_NO_OPEN"] != nil
    if testRun || (try? fm.trashItem(at: app, resultingItemURL: &trashed)) == nil {
        let old = app.deletingLastPathComponent().appendingPathComponent(".Laserdot+ previous.app")
        try? fm.removeItem(at: old)
        do {
            try fm.moveItem(at: app, to: old)
            aside = old
        } catch {
            try? fm.removeItem(at: staged)
            fail("could not move the old version out of the way: \(error.localizedDescription)")
        }
    }
    do {
        try fm.moveItem(at: staged, to: app)
    } catch {
        // Put the old one back, from wherever it went — and say where it is
        // when that fails too (never left without a word).
        let back = (trashed as URL?) ?? aside
        var restored = false
        if let back { restored = (try? fm.moveItem(at: back, to: app)) != nil }
        if restored {
            try? fm.removeItem(at: staged)
            fail("could not put the new version in place (\(error.localizedDescription)); the old one is back")
        }
        // Neither: the new copy stays where it was staged, so one copy can
        // be opened, and where both are is said.
        fail("could not put the new version in place (\(error.localizedDescription)), nor the old one back: "
             + "the old one is at \(back?.path ?? "?"), the new one at \(staged.path)")
    }
    if let aside { // in place: the old copy goes to the Trash now if it can (a test's copy is simply removed)
        var out: NSURL?
        if testRun || (try? fm.trashItem(at: aside, resultingItemURL: &out)) == nil { try? fm.removeItem(at: aside) }
    }
    if ProcessInfo.processInfo.environment["LASERDOTPLUS_UPDATE_NO_OPEN"] == nil { // CI checks the swap only
        run("/usr/bin/open", [app.path])
    }
    finish(0)
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--install"), i + 1 < args.count {
    func value(_ flag: String) -> String? {
        guard let j = args.firstIndex(of: flag), j + 1 < args.count else { return nil }
        return args[j + 1]
    }
    guard let app = value("--app"), let pid = value("--pid").flatMap({ pid_t($0) }) else {
        fail("usage: --install VERSION --app PATH --pid PID")
    }
    install(version: args[i + 1], app: URL(fileURLWithPath: app), pid: pid)
}
print(latestVersion())
