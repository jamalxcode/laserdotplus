import AppKit
import LaserdotKit
import SwiftUI

/// Groups: the results under headings (by year, month, folder, kind,
/// resolution, artist, album, camera, genre or type), each with how many and
/// how big, folded by a click. A group shows its first files; Show All puts
/// the group's word in the search and lists them all.
struct GroupsView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo

    static let bys = ["month", "year", "folder", "kind", "res", "artist", "album", "camera", "genre", "ext"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker(L("groups.by"), selection: $model.groupBy) {
                    ForEach(Self.bys, id: \.self) { b in Text(L("groups.by." + b)).tag(b) }
                }
                .fixedSize()
                if model.groupsLoading { ProgressView().controlSize(.small) }
                Spacer()
                if !model.hitGroups.isEmpty {
                    Button(model.closedGroups.isEmpty ? L("groups.foldAll") : L("groups.openAll")) {
                        model.closedGroups = model.closedGroups.isEmpty ? Set(model.hitGroups.map(\.id)) : []
                    }
                    .buttonStyle(.link)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            if model.hitGroups.isEmpty && !model.groupsLoading {
                ContentUnavailableView { Image(systemName: "rectangle.grid.1x2") } description: { Text(L("groups.none")) }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10, pinnedViews: [.sectionHeaders]) {
                        ForEach(model.hitGroups) { g in
                            Section {
                                if !model.closedGroups.contains(g.id) {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: model.tileSize * 0.7 + 12), spacing: 8)],
                                              alignment: .leading, spacing: 8) {
                                    ForEach(g.files) { h in tile(h) }
                                }
                                if g.count > UInt64(g.files.count), !g.token.isEmpty {
                                    Button(String(format: L("groups.showAll"), countText(Int(g.count), "file"))) { model.showAll(g) }
                                        .buttonStyle(.link)
                                        .padding(.leading, 4)
                                }
                            }
                        } header: { header(g) }
                    }
                }
                    .padding(10)
                    .marqueeSelect(model)
                }
            }
        }
    }

    private func header(_ g: HitGroup) -> some View {
        let open = !model.closedGroups.contains(g.id)
        return Button {
            if open { model.closedGroups.insert(g.id) } else { model.closedGroups.remove(g.id) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(Self.label(g, by: model.groupBy)).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(String(format: L("groups.count"), countText(Int(g.count), "file"), bytesText(g.bytes)))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// A group's heading in words: "March 2024", a folder's place, a kind.
    static func label(_ g: HitGroup, by: String) -> String {
        if g.label.isEmpty { return L("groups.unknown") }
        switch by {
        case "month":
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM"
            f.timeZone = TimeZone(identifier: "UTC")
            guard let d = f.date(from: g.label) else { return g.label }
            let out = DateFormatter()
            out.setLocalizedDateFormatFromTemplate("MMMM yyyy")
            out.timeZone = f.timeZone
            return out.string(from: d)
        case "folder": return friendlyPath(g.label)
        case "kind": return kindText(g.label)
        case "res", "ext": return g.label.uppercased()
        default: return g.label
        }
    }

    private func tile(_ h: Hit) -> some View {
        let selected = model.selection.contains(h.path)
        let size = model.tileSize * 0.7
        return VStack(spacing: 2) {
            if h.kind == "video" {
                ScrubThumb(path: h.path, size: size, version: "\(h.modified).\(h.size)")
            } else {
                FileIcon(path: h.path, size: size, thumbnail: h.kind == "image" || h.kind == "document", version: "\(h.modified).\(h.size)")
            }
            nameText(h).font(.caption2).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .padding(4)
        .frame(width: size + 12)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor : Color.clear))
        .contentShape(Rectangle())
        .contextMenu { FileMenu(model: model, hits: model.targets(h.path), undo: undo) }
        .tileFrame(h.path)
    }
}

/// Looks Like This: a band over the files while they are pictures that look
/// like one picture, with how many were compared and Keep Looking.
struct LooksBanner: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        if let l = model.looks {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(format: L("looks.title"), l.name)).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    if let r = l.result {
                        Text(String(format: L("looks.checked"), r.checked, r.total) + (r.done ? "" : " · " + L("looks.more")))
                            .font(.caption).foregroundStyle(.secondary)
                    } else if let p = l.problem {
                        Text(p).font(.caption).foregroundStyle(.orange)
                    } else {
                        Text(L("looks.comparing")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if l.running {
                    ProgressView().controlSize(.small)
                } else if l.result?.done == false {
                    Button(L("looks.keep")) { model.keepLooking() }
                }
                Button { model.closeLooks() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("looks.close"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.accentColor.opacity(0.1))
        }
    }
}

/// A folder selected: what is in it — kinds, size, dates, its main cameras or
/// artists and its biggest files (from the index; nothing read from disk).
struct FolderSummaryView: View {
    @ObservedObject var model: LibraryModel
    let summary: FolderSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("summary.folder.title")).font(.headline)
            // "7 files · 229 KB" (0.1.41: it said "in 0 folders").
            Text(summary.folders == 0
                ? String(format: L("summary.folder.holdsFiles"), countText(Int(summary.files), "file"), bytesText(summary.bytes))
                : String(format: L("summary.folder.holds"), countText(Int(summary.files), "file"),
                         countText(Int(summary.folders), "folder"), bytesText(summary.bytes)))
                .font(.callout).foregroundStyle(.secondary)
            if summary.oldest > 0 {
                // Labelled (0.1.41: a lone date said nothing).
                Text(summary.oldest == summary.newest ? String(format: L("summary.folder.changed"), dateText(summary.oldest))
                    : String(format: L("summary.folder.dates"), dateText(summary.oldest), dateText(summary.newest)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(summary.kinds, id: \.kind) { k in
                Button {
                    model.follow(LibraryModel.inFolder(summary.path) + " kind:" + k.kind, adding: false)
                } label: {
                    HStack {
                        Text(kindText(k.kind))
                        Spacer()
                        Text("\(k.count) · \(bytesText(k.bytes))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.caption)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("details.link.help"))
            }
            if !summary.top.isEmpty {
                Text(L("summary.folder.top")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 2)
                ForEach(summary.top, id: \.self) { t in
                    Button {
                        model.follow(LibraryModel.inFolder(summary.path) + " " + t.field + ":" + quoted(t.value), adding: false)
                    } label: {
                        HStack {
                            Text(t.value).lineLimit(1)
                            Text(title("details.key.tags." + t.field, "details.key.photo." + t.field, t.field)).foregroundStyle(.tertiary)
                            Spacer()
                            Text("\(t.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.caption)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L("details.link.help"))
                }
            }
            if !summary.biggest.isEmpty {
                Text(L("summary.folder.biggest")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 2)
                ForEach(summary.biggest) { h in
                    Button { model.show(h) } label: {
                        HStack {
                            Text(h.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(bytesText(h.size)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.caption)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
    }

    private func quoted(_ v: String) -> String {
        v.contains(where: { $0 == " " || $0 == "\"" || $0 == ":" })
            ? "\"" + v.replacingOccurrences(of: "\"", with: "\\\"") + "\"" : v
    }

    private func title(_ a: String, _ b: String, _ fallback: String) -> String {
        for k in [a, b] where L(k) != k { return L(k) }
        return fallback
    }
}

/// Under the preview: a few files related to the selected one, each with why
/// (looks alike, same shoot, same place, album, artist, length, beside it).
struct RelatedStrip: View {
    @ObservedObject var model: LibraryModel
    let items: [TaggedHit]
    /// Which way of being related shows ("" all; 0.1.49, the owner's
    /// redesign: "Same day, Same place, Looks alike, Same folder" tabs).
    @State private var way = ""

    var body: some View {
        let ways = items.reduce(into: [String]()) { if !$0.contains($1.reason) { $0.append($1.reason) } }
        let shown = way.isEmpty || !ways.contains(way) ? items : items.filter { $0.reason == way }
        VStack(alignment: .leading, spacing: 6) {
            if ways.count > 1 {
                Picker(L("related.by"), selection: $way) {
                    Text(L("related.all")).tag("")
                    ForEach(ways, id: \.self) { w in Text(L("related." + w)).tag(w) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            // A grid that wraps to the pane's width (0.1.39, the review: a
            // sideways strip cut the third one off).
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 110), spacing: 8, alignment: .top)],
                      alignment: .leading, spacing: 8) {
                ForEach(shown) { r in
                    Button { model.show(r.hit) } label: {
                        VStack(spacing: 2) {
                            FileIcon(path: r.hit.path, size: 64, thumbnail: r.hit.kind == "image" || r.hit.kind == "video" || r.hit.kind == "document", version: "\(r.hit.modified).\(r.hit.size)")
                            Text(r.hit.name).font(.caption2).lineLimit(1).truncationMode(.middle)
                            Text(L("related." + r.reason)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(r.hit.name)
                }
            }
        }
        .padding(.top, 4)
    }
}

/// Clean Up ▸ Odd Ones Out: files that don't fit their folder — a video among
/// photos, an SD video among 4K ones, a file far bigger or smaller than the
/// ones beside it. A list to look through; nothing is ticked.
final class OddModel: ObservableObject {
    enum Phase { case idle, scanning, done }
    @Published var phase = Phase.idle
    @Published var items: [TaggedHit] = []
    @Published var chosen: Set<String> = []
    @Published var problem: String?
    let engine: Engine
    init(engine: Engine) { self.engine = engine }

    var chosenBytes: UInt64 { items.filter { chosen.contains($0.hit.path) }.reduce(0) { $0 + $1.hit.size } }

    func scan(place: String) {
        guard phase != .scanning else { return }
        phase = .scanning
        problem = nil
        let engine = self.engine
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = Result { try engine.oddOnesOut(place: place) }
            DispatchQueue.main.async {
                guard let self else { return }
                switch r {
                case let .success(found): self.items = found
                case let .failure(e): self.items = []; self.problem = (e as? LaserdotError)?.message ?? e.localizedDescription
                }
                self.chosen = []
                self.phase = .done
            }
        }
    }

    /// Why a file is odd, in words.
    static func note(_ t: TaggedHit) -> String {
        switch t.reason {
        case "kind": return String(format: L("odd.kind"), kindText(t.own), L("odd.kinds." + t.detail))
        case "resolution": return String(format: L("odd.resolution"), res(t.own), res(t.detail))
        case "bigger": return String(format: L("odd.bigger"), t.detail)
        case "smaller": return String(format: L("odd.smaller"), t.detail)
        default: return t.reason
        }
    }

    private static func res(_ r: String) -> String {
        ["sd", "4k", "8k"].contains(r) ? r.uppercased() : r
    }
}

struct OddView: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var odd: OddModel
    let footer: (Int, UInt64, @escaping () -> Void) -> AnyView
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(spacing: 0) {
            ModeHeader(symbol: "puzzlepiece", title: L("odd.title"), detail: model.placeTitle, done: nil) {
                Button(odd.phase == .idle ? L("cleanup.find") : L("dupes.again")) { model.worthLookedAt = model.place; odd.scan(place: model.placeName) }
                    .disabled(odd.phase == .scanning)
            }
            Divider()
            switch odd.phase {
            case .idle: empty("puzzlepiece", L("odd.intro"))
            case .scanning: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .done:
                if let p = odd.problem {
                    empty("exclamationmark.triangle", p)
                } else if odd.items.isEmpty {
                    empty("checkmark.circle", L("odd.none"))
                } else {
                    CleanupTable(model: model,
                                 rows: odd.items.map { CleanRow(path: $0.hit.path, size: $0.hit.size, note: OddModel.note($0), isDir: false) },
                                 isChosen: { odd.chosen.contains($0) },
                                 toggle: { p in if odd.chosen.contains(p) { odd.chosen.remove(p) } else { odd.chosen.insert(p) } })
                    footer(odd.chosen.count, odd.chosenBytes) {
                        let paths = Array(odd.chosen)
                        model.trashInBackground(paths, undo: undo) { gone, _ in
                            odd.items.removeAll { gone.contains($0.hit.path) }
                            odd.chosen.subtract(gone)
                        }
                    }
                }
            }
        }
    }

    private func empty(_ symbol: String, _ text: String) -> some View {
        ContentUnavailableView { Image(systemName: symbol) } description: { Text(text) }
    }
}
