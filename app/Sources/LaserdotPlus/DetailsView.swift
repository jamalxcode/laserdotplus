import LaserdotKit
import SwiftUI
import UniformTypeIdentifiers

/// Everything about the selected file: a large preview (move the pointer
/// across a video to flip through it), a storyboard of twelve frames for
/// videos, and what the engine reads from the file — tracks, languages,
/// camera, tags, a data file's columns. Several selected: how many, how big.
struct DetailsView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo

    var body: some View {
        Group {
            let hits = model.selectedHits
            if hits.count == 1, let h = hits.first {
                one(h)
            } else if hits.count > 1 {
                many(hits)
            } else if model.showDupes {
                // Clean Up shows each list's count itself (0.1.46: the same
                // numbers were in the side panel and in Clean Up).
                Text(L("details.chooseFile")).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            } else {
                PlaceSummary(model: model, dupes: model.dupes)
            }
        }
        // The pane keeps the width it was given whatever it shows: a wider
        // content pushed the split, the files reflowed under the mouse, and a
        // double click opened the file that moved there (the owner).
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .layoutPriority(-1)
    }

    /// A slim pane: the preview takes its width, the details are small.
    private func one(_ h: Hit) -> some View {
        GeometryReader { g in
            let edge = model.viewMode == .preview ? 96 : max(120, g.size.width - 28)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Group {
                        if h.kind == "video" {
                            ScrubThumb(path: h.path, size: edge - 8, version: "\(h.modified).\(h.size)")
                        } else {
                            FileIcon(path: h.path, size: edge, thumbnail: true, version: "\(h.modified).\(h.size)")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .onTapGesture(count: 2) { model.open([h]) }
                    details(h)
                }
                .padding(14)
            }
        }
    }

    @ViewBuilder private func details(_ h: Hit) -> some View {
                // The name, what it is and how big, and a ⋯ menu; the things
                // to do are in the bar under the files (0.1.47, the redesign).
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.name).font(.headline).textSelection(.enabled).lineLimit(3)
                        Text([kindText(h.kind), h.isDir ? "" : bytesText(h.size)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Menu {
                        Button(L("action.open")) { model.open([h]) }
                        Button(L("action.reveal")) { model.reveal([h]) }
                        Button(L("rename.menu")) { model.renamePrompt(h, undo: undo) }
                        Divider()
                        Button(L("action.trash"), role: .destructive) { model.trash([h], undo: undo) }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(L("details.more"))
                }
                // Each part folds (0.1.47, the redesign): File, then what the
                // engine read (Photo, Video…), Dates, Frames, Related files.
                Fold(L("details.fold.file"), "doc") { facts(h) }
                if let d = model.details, d.path == h.path {
                    ForEach(d.sections.filter { $0.id != "dates" && $0.rows.contains { !Self.isMapped($0) } }, id: \.id) { s in
                        // The engine's own "File" part is the format (the File fold is ours).
                        let t = title("details.section." + s.id, s.id)
                        Fold(t == L("details.fold.file") ? L("details.fold.format") : t, Self.symbol(s.id)) { section(s) }
                    }
                } else if h.kind == "video" || h.kind == "audio" || h.kind == "image" || h.kind == "document" {
                    ProgressView().controlSize(.small)
                }
                Fold(L("details.fold.dates"), "calendar") { dates(h) }
                if h.kind == "video" {
                    Fold(L("details.fold.frames"), "film") { Storyboard(path: h.path) }
                }
                if h.isDir, let s = model.folderSummary, s.path == h.path {
                    FolderSummaryView(model: model, summary: s)
                }
                if !h.isDir, !model.related.isEmpty {
                    Fold(String(format: L("details.fold.related"), model.related.count), "square.stack.3d.up") {
                        RelatedStrip(model: model, items: model.related)
                    }
                }
    }

    private func many(_ hits: [Hit]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: L("results.selected"), hits.count, bytesText(hits.reduce(0) { $0 + $1.size })))
                .font(.headline)
            actions(hits)
            if hits.filter({ !$0.isDir }).count > 1 {
                Button { model.showCommon(hits) } label: { Label(L("action.common"), systemImage: "point.3.filled.connected.trianglepath.dotted") }
                    .controlSize(.small)
                    .help(L("action.common.help"))
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(_ hits: [Hit]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(L("action.open")) { model.open(hits) }
                Button(L("action.reveal")) { model.reveal(hits) }
            }
            // Find Similar ▸ by… for one file (0.1.39, the review: it was
            // only in the right-click menu).
            if hits.count == 1, let h = hits.first, !h.isDir {
                Menu {
                    ForEach(LibraryModel.similarWays(h), id: \.self) { way in
                        Button(L("similar.by." + way)) { model.findSimilar(h, by: way) }
                    }
                } label: {
                    Label(L("action.similar"), systemImage: "square.stack.3d.down.right")
                }
                .fixedSize()
                .help(L("similar.help"))
            }
            // Named and apart from Open (0.1.46: a bare trash can beside Open
            // was easy to click by mistake).
            Button(role: .destructive) { model.trash(hits, undo: undo) } label: {
                Label(L("action.trash"), systemImage: "trash").labelStyle(.titleAndIcon)
            }
            .padding(.top, 4)
        }
        .controlSize(.small)
    }

    /// What it is, where, and every date it carries (the owner: "last opened,
    /// date created, and other file time attributes ... include them"), at
    /// the top. Last opened and date added say "Not recorded" when macOS has
    /// no record of them (a file never opened, or copied by a tool that
    /// does not record it).
    private func facts(_ h: Hit) -> some View {
        let loaded = model.details.flatMap { $0.path == h.path ? $0 : nil }
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
            row(L("details.name"), h.name)
            row(L("details.kind"), kindText(h.kind))
            if !h.isDir {
                // "6.8 MB (6,781,352 bytes)".
                row(L("details.size"), bytesText(h.size) + (h.size >= 1000 ? " (" + String(format: L("details.bytes"), h.size.formatted()) + ")" : ""))
            }
            row(L("details.where"), whereText(h.path), filter: LibraryModel.inFolder((h.path as NSString).deletingLastPathComponent))
            row(L("details.fullPath"), h.path)
            // Where it was taken, at the top beside where it is (0.1.42): the
            // place and a short Map ↗ (not repeated in the Photo section).
            if let loc = loaded?.sections.flatMap(\.rows).first(where: { $0.key == "photo.location" }),
               let url = Self.mapURL(loc.value) {
                locationRow(L("details.key.photo.location"), loc.value, filter: loc.filter, url: url)
            }
        }
    }

    /// Each date on its own row (0.1.46, the owner chose plain rows: "also
    /// modified, added to folder" was hard to read).
    private func dates(_ h: Hit) -> some View {
        let loaded = model.details.flatMap { $0.path == h.path ? $0 : nil }
        let dates = loaded?.sections.first { $0.id == "dates" }?.rows ?? []
        let date = { (key: String) in dates.first { $0.key == key }.map { engineDateText($0.value) } }
        let link = { (key: String) in dates.first { $0.key == key }?.filter }
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
            ForEach(Array(dateRows(h, loaded: loaded, date: date, link: link).enumerated()), id: \.offset) { _, d in
                row(d.label, d.value, filter: d.filter)
            }
        }
    }

    /// A section's picture.
    static func symbol(_ id: String) -> String {
        switch id {
        case "photo", "image": return "camera"
        case "video": return "film"
        case "audio": return "waveform"
        case "location": return "mappin.and.ellipse"
        case "tags": return "tag"
        case "document", "data": return "doc.text"
        default: return "info.circle"
        }
    }

    typealias DateRow = (label: String, value: String, filter: String?)

    /// Every date the file carries, in order (a date not recorded says so).
    private func dateRows(_ h: Hit, loaded: FileDetails?, date: (String) -> String?, link: (String) -> String?) -> [DateRow] {
        var rows: [DateRow] = [
            (L("details.key.dates.created"), date("dates.created") ?? (h.created > 0 ? dateText(h.created) : L("details.notRecorded")),
             link("dates.created")),
            (L("details.key.dates.modified"), date("dates.modified") ?? (h.modified > 0 ? dateText(h.modified) : "…"),
             link("dates.modified")),
        ]
        if loaded != nil {
            rows.append((L("details.key.dates.opened"), date("dates.opened") ?? L("details.notRecorded"), nil))
            rows.append((L("details.key.dates.added"), date("dates.added") ?? L("details.notRecorded"), nil))
            if let c = date("dates.changed") { rows.append((L("details.key.dates.changed"), c, nil)) }
        }
        return rows
    }

    private func section(_ s: DetailSection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                // The location is at the top (facts), with its Map ↗.
                ForEach(Array(s.rows.filter { !Self.isMapped($0) }.enumerated()),
                        id: \.offset) { _, r in
                    row(title("details.key." + r.key, r.key), value(r.value), filter: r.filter)
                }
            }
        }
    }

    private func row(_ label: String, _ value: String, filter: String? = nil) -> some View {
        GridRow {
            // Titles bigger and bolder, so they show (the owner).
            Text(label).font(.callout.weight(.semibold)).foregroundStyle(.primary).gridColumnAlignment(.trailing)
            if let filter, !filter.isEmpty {
                // A detail is a link: the files that share it (⌘-click adds it
                // to the search instead).
                DetailLink(text: value) {
                    model.follow(filter, adding: NSEvent.modifierFlags.contains(.command))
                }
            } else {
                Text(value).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
            }
        }
    }

    /// Where a picture was taken: the place (files taken near it) and a short
    /// "Map ↗" that opens Google Maps in the browser (the owner: "a url that
    /// opens google maps via a browser, not an app ... links short"). Only a
    /// click sends the place, and then from the browser, not from Laserdot+.
    private func locationRow(_ label: String, _ value: String, filter: String?, url: URL) -> some View {
        GridRow {
            Text(label).font(.callout.weight(.semibold)).foregroundStyle(.primary).gridColumnAlignment(.trailing)
            HStack(spacing: 8) {
                if let filter, !filter.isEmpty {
                    DetailLink(text: Self.shortPlace(value)) {
                        model.follow(filter, adding: NSEvent.modifierFlags.contains(.command))
                    }
                } else {
                    Text(Self.shortPlace(value)).font(.callout).foregroundStyle(.secondary)
                }
                DetailLink(text: L("details.map")) { Self.openInBrowser(url) }
                    .help(L("details.map.help"))
            }
        }
    }

    /// A location shown at the top with its map link.
    static func isMapped(_ r: DetailRow) -> Bool { r.key == "photo.location" && mapURL(r.value) != nil }

    /// "29.37590, 47.97740" → Google Maps at that point; nil when it is not a place.
    static func mapURL(_ value: String) -> URL? {
        let parts = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        return URL(string: "https://www.google.com/maps?q=\(parts[0]),\(parts[1])")
    }

    /// "29.376, 47.977": three decimals (about 100 m) are short and enough to read.
    static func shortPlace(_ value: String) -> String {
        let parts = value.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2 else { return value }
        return String(format: "%.3f, %.3f", parts[0], parts[1])
    }

    /// In the browser, not an app: the app that opens web pages (a Maps app
    /// that claims google.com links is passed over).
    static func openInBrowser(_ url: URL) {
        let ws = NSWorkspace.shared
        if let browser = ws.urlForApplication(toOpen: UTType.html) {
            ws.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
        } else {
            ws.open(url)
        }
    }

    private func title(_ key: String, _ fallback: String) -> String {
        let s = L(key)
        return s == key ? fallback : s
    }

    private func value(_ v: String) -> String { v == "yes" ? L("details.yes") : engineDateText(v) }
}

/// A detail that finds more files like it: in the link colour, so it shows
/// it can be clicked (0.1.39, the review: grey until the pointer was on it),
/// underlined under the pointer.
struct DetailLink: View {
    let text: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(text).font(.callout).foregroundStyle(Color(nsColor: .linkColor))
                .underline(hover).lineLimit(3).multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L("details.link.help"))
    }
}

/// Twelve frames across a video, to tell what it is at a glance (frames are
/// read off the main thread, a few at a time, and kept in memory only).
struct Storyboard: View {
    let path: String
    @State private var frames: [Int: NSImage] = [:]
    @State private var framesFor = ""
    private static let count = 12

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 2), spacing: 3) {
            ForEach(0..<Self.count, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.12))
                    if framesFor == path, let img = frames[i] {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
        }
        .task(id: path) {
            frames = [:]
            framesFor = path
            for i in 0..<Self.count {
                if Task.isCancelled { return }
                let at = (Double(i) + 0.5) / Double(Self.count)
                if let img = await VideoFrames.frame(path, at: at, edge: 120), !Task.isCancelled {
                    frames[i] = img
                }
            }
        }
    }
}

/// Nothing selected: the place in a line, then the space each clean-up could
/// free here, with a button to look (0.1.39, the review: the kinds and biggest
/// folders bars repeated the choice bands above the files).
struct PlaceSummary: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var dupes: DupesModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // No heading: the place is in the sidebar, how many files and
                // how big in the bottom bar (0.1.46: "Everywhere" three times).
                FreeSpaceList(model: model, dupes: dupes, junk: model.junk, big: model.bigOld,
                              broken: model.broken, unwanted: model.unwanted, odd: model.odd)
                if case let .drive(name) = model.place {
                    DriveTrashLine(mount: Place.mount(of: name)).id(name)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The space each clean-up could free in this place: duplicates, then each
/// Worth a Look reason, with Show to open its list. Only what was looked for
/// here counts; Look shows what each would free.
struct FreeSpaceList: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var dupes: DupesModel
    @ObservedObject var junk: JunkModel
    @ObservedObject var big: BigOldModel
    @ObservedObject var broken: BrokenModel
    @ObservedObject var unwanted: UnwantedModel
    @ObservedObject var odd: OddModel

    var body: some View {
        // What any look in this place found shows (0.1.41: only Look at All
        // counted, so the list stayed dashes after a look from Clean Up).
        let here = model.worthLookedAt == model.place
        let dupesFound: (count: Int, bytes: UInt64)? = dupes.phase == .done ? (dupes.toRemove.count, dupes.bytesToFree) : nil
        let looked = dupes.phase != .idle || (here && WorthReason.allCases.contains { $0.found(in: model) != nil || $0.busy(in: model) })
        VStack(alignment: .leading, spacing: 6) {
            Text(L("free.title")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if !looked {
                // Nothing looked at yet: one line and one button, not six dashes.
                Text(L("free.notYet")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                line(symbol: "square.on.square", title: L("cleanup.duplicates"), found: dupesFound,
                     busy: dupes.phase == .scanning) { model.openCleanup(.duplicates) }
                ForEach(WorthReason.allCases, id: \.self) { r in
                    line(symbol: r.symbol, title: r.title, found: here ? r.found(in: model) : nil,
                         busy: here && r.busy(in: model)) { model.openWorth(r) }
                }
            }
            if !here {
                // From the index only, at once; duplicates, which read the
                // files, have their own Find in Clean Up.
                Button(L("free.look")) { model.lookForAll() }
                    .controlSize(.small)
                    .help(L("free.look.help"))
            }
        }
    }

    /// One clean-up: its icon and name, what it found (or "—"), and Show.
    private func line(symbol: String, title: String, found: (count: Int, bytes: UInt64)?, busy: Bool,
                      show: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 16)
            Text(title).font(.caption).lineLimit(1)
            Spacer(minLength: 4)
            if let found {
                Text(found.count == 0 ? L("free.none") : bytesText(found.bytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(found.count == 0 ? Color.secondary : Color.primary)
                    .help(countText(found.count, "file"))
            } else if busy {
                ProgressView().controlSize(.mini)
            } else {
                Text("—").font(.caption).foregroundStyle(.tertiary)
            }
            Button(L("free.show"), action: show)
                .buttonStyle(.link)
                .font(.caption)
        }
    }
}

/// A part of the side panel with a header that folds it (0.1.47, the
/// redesign). Folded parts are remembered while the app runs only.
struct Fold<Content: View>: View {
    let title: String
    let symbol: String
    let content: () -> Content
    @State private var open = true

    init(_ title: String, _ symbol: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.12)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: symbol).frame(width: 18)
                    Text(title).font(.headline)
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.10)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { content().padding(.horizontal, 4) }
        }
    }
}
