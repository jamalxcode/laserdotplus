import AppKit
import LaserdotKit
import SwiftUI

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
        // A folder is a pill, "In Photos ✕", not its path in the box (0.1.41:
        // in:"/var/folders/…/fixtures" filled the search box).
        let (folders, rest) = Self.splitFolders(filter)
        if adding {
            text = (text.trimmingCharacters(in: .whitespaces) + " " + rest).trimmingCharacters(in: .whitespaces)
        } else {
            activeView = nil
            filters = [:]
            excluded = []
            text = rest
        }
        for f in folders {
            let g = "follow:" + f.token // each its own group: two folders are both kept, not either
            if filters[g] == nil { toggle(g, f.token, label: String(format: L("choices.inFolder"), f.name)) }
        }
        closeSuggestions()
        schedule(now: true)
    }

    /// The in:"<path>" words of a search, each with the folder's name, and the
    /// rest of the words.
    static func splitFolders(_ q: String) -> (folders: [(token: String, name: String)], rest: String) {
        guard let re = try? NSRegularExpression(pattern: #"in:"((?:[^"\\]|\\.)*)""#) else { return ([], q) }
        let ns = q as NSString
        var folders: [(token: String, name: String)] = []
        for m in re.matches(in: q, range: NSRange(location: 0, length: ns.length)) {
            let path = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "\\\"", with: "\"")
            folders.append((ns.substring(with: m.range), (path as NSString).lastPathComponent))
        }
        let rest = re.stringByReplacingMatches(in: q, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            .split(separator: " ").joined(separator: " ")
        return (folders, rest)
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

    func runLooks() {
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
