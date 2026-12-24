import LaserdotKit
import SwiftUI

/// The window centres on the files (the owner: "the focus to be on the files
/// being reviewed and looked at and arranged, with other functions
/// surrounding it"): a few lines at the top to search (the search box, the
/// view, then places and choices), the files in the middle, a slim pane on
/// the right with the preview and the file's details, and a bottom margin
/// about the selected file. The top area and the right pane are resized by
/// dragging their edges.
struct MainView: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @State private var columns = NavigationSplitViewVisibility.all
    private var sidebarShown: Bool { columns != .detailOnly }

    /// The inspector shows unless Review or Clean Up takes the window.
    private var inspector: Binding<Bool> {
        Binding(get: { model.showInspector && model.reviewIndex == nil },
                set: { v in if model.reviewIndex == nil { model.showInspector = v } })
    }

    var body: some View {
        // Finder's layout (the owner chose it): the places in a sidebar, the
        // files in the middle, the file's preview and details in an inspector,
        // the controls in the window's toolbar.
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(model: model, drives: drives, views: model.views)
                .navigationSplitViewColumnWidth(min: 150, ideal: 190, max: 320)
        } detail: {
            VStack(spacing: 0) {
                // The top hugs what it shows (no empty band above the files).
                TopArea(model: model, drives: drives)
                Divider()
                // Clean Up is shown in the files' place, like another place,
                // with the inspector beside it (it covered the files before).
                Group {
                    if model.showDupes {
                        CleanupView(model: model, drives: drives, junk: model.junk, big: model.bigOld)
                    } else {
                        FilesArea(model: model, drives: drives)
                    }
                }
                .frame(minWidth: 360, minHeight: 240)
                // Review takes the whole middle.
                .overlay { if model.reviewIndex != nil { ReviewView(model: model) } }
                // What to do with the chosen files (0.1.47).
                if model.reviewIndex == nil && !model.showDupes && !model.selection.isEmpty {
                    Divider()
                    ActionBar(model: model)
                }
                if !model.tray.isEmpty {
                    Divider()
                    TrayBar(model: model)
                }
                Divider()
                BottomBar(model: model, drives: drives)
            }
            .inspector(isPresented: inspector) {
                DetailsView(model: model)
                    .inspectorColumnWidth(min: 200, ideal: 240, max: 460)
            }
            .toolbar { MainToolbar(model: model) }
        }
        .navigationTitle("Laserdot+")
        .navigationSubtitle(subtitle)
        .sheet(item: $drives.info) { s in DriveInfoView(drive: s.drive, drives: drives, model: model) }
        .sheet(isPresented: $model.showCompare) { ComparePlacesView(model: model, drives: drives) }
        .sheet(isPresented: Binding(get: { !model.comparing.isEmpty }, set: { if !$0 { model.comparing = [] } })) { FilesCompareView(model: model) }
        .sheet(isPresented: $model.showHealth) { DriveHealthView(drives: drives) }
        .sheet(isPresented: Binding(get: { model.common != nil }, set: { if !$0 { model.common = nil } })) { CommonView(model: model) }
    }

    /// Where you are and how much is there, under the title (as in Finder).
    private var subtitle: String {
        let busy = model.status?.indexing != nil || drives.drives.contains(where: \.indexing)
        // The count is in the bottom bar only (0.1.40: it was in three places);
        // the place is in the sidebar (0.1.46: "Everywhere" was said three
        // times) — here only when the sidebar is hidden or a saved view shows.
        let place = sidebarShown ? "" : model.placeTitle
        return [place, busy ? L("status.indexingShort") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The window's toolbar: how the files are shown, their order, the tools, and
/// the inspector.
struct MainToolbar: ToolbarContent {
    @ObservedObject var model: LibraryModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            // Range sliders over the choices (size, length, date, height).
            Toggle(isOn: $model.showRanges) { Label(L("ranges.toggle"), systemImage: "chart.bar.xaxis") }
                .toggleStyle(.button)
                .labelStyle(.titleAndIcon) // the review: an icon alone did not say what it was
                .help(L("ranges.toggle.help"))
            // The quick way through a drive: one file at a time, K keeps,
            // T trashes, Space plays (⌘R).
            Toggle(isOn: Binding(get: { model.reviewIndex != nil },
                                 set: { on in if on { model.startReview() } else { model.reviewIndex = nil } })) {
                Label(L("review.start"), systemImage: "rectangle.stack.badge.play")
            }
            .toggleStyle(.button)
            .labelStyle(.titleAndIcon)
            .help(L("review.help"))
            .disabled(model.results.isEmpty && model.reviewIndex == nil)
            Button { model.showInspector.toggle() } label: { Label(L("inspector.toggle"), systemImage: "sidebar.right") }
                .help(L("inspector.toggle"))
        }
    }
}

/// The top: the search box, then the choice bands (scrolling when the area is
/// made small). The places are in the sidebar, the controls in the toolbar.
struct TopArea: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    /// The choices' natural height: the area is that tall (up to a cap,
    /// then it scrolls), never taller.
    @State private var choicesHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SearchBox(model: model, drives: drives)
                .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            if !model.suggestions.isEmpty {
                SuggestionRow(model: model)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            }
            // Review shows one file at a time: no choices or ranges over it
            // (the review: they took a third of the window for nothing).
            if model.reviewIndex == nil {
                ScrollView(.vertical) {
                    ChoicesArea(model: model)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: ChoicesHeightKey.self, value: g.size.height)
                        })
                }
                .frame(height: min(choicesHeight, 260))
                .onPreferenceChange(ChoicesHeightKey.self) { choicesHeight = $0 }
                if model.showRanges {
                    Divider().padding(.horizontal, 10)
                    RangesBar(model: model)
                }
                if !model.showDupes { ViewBar(model: model) }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The order and the way the files are shown, in words, over the files
/// (0.1.47, the owner's redesign: "Sort: Relevance ▾" on the left, List ·
/// Grid · Contact sheet · Groups on the right).
struct ViewBar: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                // The usual sorts; Last Opened (dates read from the files)
                // shows as chosen in its own line.
                Picker(L("sort.by"), selection: Binding(get: { model.openedOrder == nil ? model.sort : SortKey.opened },
                                                        set: { k in
                                                            if k == .opened { model.sortByOpened(reverse: model.reverse) } else { model.openedOrder = nil; model.sort = k; model.schedule(now: true) }
                                                        })) {
                    ForEach([SortKey.modified, .created, .opened, .name, .size, .kind, .relevance], id: \.self) { k in
                        Text(L("sort." + k.rawValue)).tag(k)
                    }
                }
                .pickerStyle(.inline)
                Toggle(L("sort.reverse"), isOn: Binding(get: { model.openedOrder ?? model.reverse },
                                                        set: { r in
                                                            if model.openedOrder != nil { model.sortByOpened(reverse: r) } else { model.reverse = r }
                                                        }))
            } label: {
                Text(L("sort.label") + " " + (model.openedOrder != nil ? L("sort.opened") : L("sort." + model.sort.rawValue)))
            }
            .fixedSize()
            .help(L("sort.by"))
            Spacer()
            Picker(L("menu.view"), selection: $model.viewMode) {
                ForEach(ViewMode.shown, id: \.self) { m in
                    Label(L("view." + m.word), systemImage: m.symbol).labelStyle(.titleAndIcon).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(L("menu.view"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

/// The search box: plain words or filters (`res:4k`, `kind:video since:30d`).
struct SearchBox: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            FilterPills(model: model, drives: drives)
            TextField(model.pills.isEmpty ? L("search.prompt") : "", text: $model.text)
                .textFieldStyle(.plain)
                .focused($focused)
                .onChange(of: model.focusSearch) { _, _ in focused = true }
                // Tab / → / ↓ / ↑ / Return / Esc for the suggestions are
                // handled by LibraryModel.searchKey (a key monitor).
                .onChange(of: focused) { _, f in model.searchFocused = f }
                // The rest of the suggested word in grey after the text.
                .overlay(alignment: .leading) {
                    if let c = model.completion {
                        HStack(spacing: 0) {
                            Text(model.text).opacity(0)
                            Text(c.rest).foregroundStyle(.tertiary)
                        }
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            if !model.text.isEmpty || model.hasFilters {
                Button {
                    model.text = ""
                    model.clearFilters()
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help(L("filters.clear"))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        // A darker, bolder frame draws the eye to it (the owner); the system's
        // accent colour while typing in it, as macOS's own fields.
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(focused ? Color.accentColor : Color.primary.opacity(0.55), lineWidth: focused ? 2.5 : 2))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }
}

/// The middle: the files as a list, thumbnails, contact sheet or groups.
struct FilesArea: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(spacing: 0) {
            LooksBanner(model: model)
            files
        }
    }

    /// Files read so far while this Mac's folders or a drive are indexed
    /// (nil when nothing is being read).
    private var readingCount: Int? {
        if let p = model.status?.indexing { return Int(p.done) }
        let busy = drives.drives.filter { drives.isWaiting($0) }
        return busy.isEmpty ? nil : Int(busy.reduce(UInt64(0)) { $0 + $1.entries })
    }

    /// Nothing typed or chosen (a place may be): the whole place is shown.
    private var browsing: Bool {
        model.text.trimmingCharacters(in: .whitespaces).isEmpty && model.pills.allSatisfy(\.isPlace)
    }

    @ViewBuilder private var files: some View {
        Group {
            if model.looks != nil, model.results.isEmpty {
                // Looks Like This: still comparing, or nothing alike yet.
                ContentUnavailableView {
                    Label(model.looks?.running == true ? L("looks.comparing") : L("looks.none"), systemImage: "photo.on.rectangle.angled")
                }
            } else if model.results.isEmpty, case let .drive(name) = model.place, let wait = drives.waiting(named: name) {
                // A chosen drive that is not ready yet: say what it waits for.
                ContentUnavailableView {
                    Label(name, systemImage: "hourglass")
                } description: {
                    Text(wait + "\n" + L("drive.waiting.help"))
                }
            } else if model.results.isEmpty, model.problem == nil, browsing, let n = readingCount {
                // Nothing yet while drives are read (0.1.41: a blank list).
                ContentUnavailableView {
                    Label(L("results.reading"), systemImage: "externaldrive.badge.timemachine")
                } description: {
                    Text(n > 0 ? String(format: L("results.readingSoFar"), countText(n, "file")) : L("results.readingHelp"))
                }
            } else if model.results.isEmpty && !model.searching {
                ContentUnavailableView {
                    // "No files match" for a search; "No files here yet" for a place with none.
                    Label(model.problem ?? (browsing ? L("results.none") : L("results.noMatch")),
                          systemImage: "magnifyingglass")
                } description: {
                    if !model.ways.isEmpty { Text(L("relax.help")) }
                } actions: {
                    // What to drop to find something, with how many it finds.
                    ForEach(model.ways, id: \.self) { w in
                        Button(String(format: L("relax.without"), w.removed, countText(Int(w.count), "file"))) { model.take(w) }
                    }
                    if model.hasFilters {
                        Button(L("filters.clear")) { model.clearFilters() }
                    }
                }
            } else {
                switch model.viewMode {
                case .list: ResultsList(model: model)
                case .grid: ResultsGrid(model: model)
                case .sheet: ContactSheet(model: model)
                case .groups:
                    // Looks Like This shows its pictures as thumbnails.
                    if model.looks != nil { ResultsGrid(model: model) } else { GroupsView(model: model) }
                case .preview: PreviewView(model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onKeyPress(.space) {
            model.quickLook()
            return .handled
        }
        .onDeleteCommand { if model.reviewIndex == nil && !model.showDupes { model.trashSelected(model.selectedHits, undo: undo) } }
        // A folder dropped on the window (from Finder) is indexed.
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter { u in
                var dir: ObjCBool = false
                return u.isFileURL && FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) && dir.boolValue
            }
            folders.forEach { model.index(folder: $0.path) }
            return !folders.isEmpty
        }
    }
}

/// The bottom margin: about the selected file — its name, kind, size, date
/// and details, and its full path (selectable, to copy); several selected:
/// how many and how big; none: how many files, Select All. Work in progress
/// (indexing, a notice) on the right.
struct BottomBar: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @Environment(\.undoManager) private var undo

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            let hits = model.selectedHits
            // One file: its line only when the side panel, which says all of
            // it, is hidden (0.1.40: the two repeated each other).
            let panel = model.showInspector && model.reviewIndex == nil
            if hits.count == 1, let h = hits.first, !panel {
                FileIcon(path: h.path, size: 26, thumbnail: h.kind == "image" || h.kind == "video", version: "\(h.modified).\(h.size)")
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(h.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        let opened = model.details.flatMap { $0.path == h.path ? $0 : nil }?
                            .sections.first { $0.id == "dates" }?.rows.first { $0.key == "dates.opened" }?.value
                        Text(([kindText(h.kind), h.isDir ? "" : bytesText(h.size),
                               String(format: L("bar.modified"), dateText(h.modified)),
                               h.created > 0 ? String(format: L("bar.created"), dateText(h.created)) : "",
                               opened.map { String(format: L("bar.opened"), $0) } ?? ""] + h.badges)
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    PathCrumbs(model: model, path: h.path).font(.caption)
                }
                .layoutPriority(1)
            } else if hits.count > 1 {
                Image(systemName: "square.stack").font(.title3).foregroundStyle(.secondary)
                Text(String(format: L("results.selected"), hits.count, bytesText(hits.reduce(0) { $0 + $1.size })))
                    .fontWeight(.semibold)
                Text(countText(Int(model.total), "item")).foregroundStyle(.secondary).monospacedDigit()
                // Bulk removal in one click (the owner: "command click select
                // media one by one and allow a delete"); ⌫ does the same. Only
                // when the side panel, which has its own, is hidden (0.1.41).
                if !panel {
                    Button(role: .destructive) {
                        model.trashSelected(hits, undo: undo)
                    } label: {
                        Label(String(format: L("bulk.trash"), hits.count), systemImage: "trash")
                    }
                    .help(L("bulk.trash.help"))
                }
                Button(L("bulk.deselect")) { model.selection = [] }.buttonStyle(.link)
            } else {
                Text(countText(Int(model.total), "item")).monospacedDigit()
                // No "Zero KB" for a list of folders (0.1.41).
                if !model.canLoadMore, model.results.contains(where: { !$0.isDir }) {
                    Text(bytesText(model.results.reduce(0) { $0 + $1.size })).foregroundStyle(.secondary).monospacedDigit()
                }
                if case let .drive(name) = model.place, let d = drives.drives.first(where: { $0.name == name }), d.totalBytes > 0 {
                    Text(String(format: L("drive.free"), bytesText(d.freeBytes))).foregroundStyle(.secondary)
                }
                if model.total > 0 {
                    Button(String(format: L("results.selectAll"), model.total)) { model.selectAll() }.buttonStyle(.link)
                }
            }
            if model.canLoadMore {
                Button(L("results.more")) { model.loadMore() }.buttonStyle(.link)
            }
            Spacer(minLength: 8)
            // Where the chosen file is, each folder a click away (0.1.47).
            if hits.count == 1, let h = hits.first, panel {
                PathCrumbs(model: model, path: h.path)
                    .frame(maxWidth: 420, alignment: .trailing)
            }
            if undo?.canUndo == true {
                Button { undo?.undo() } label: { Label(L("action.undo"), systemImage: "arrow.uturn.backward") }
                    .help(undo?.undoActionName.isEmpty == false ? undo!.undoMenuItemTitle : L("action.undo"))
            }
            if model.openedOrder != nil && model.searching {
                // Reading each file's last-opened date (remembered after the first time).
                ProgressView().controlSize(.small)
                Text(L("sort.opened.reading")).foregroundStyle(.secondary).lineLimit(1)
            }
            if let m = model.moving {
                ProgressView(value: Double(m.done), total: Double(max(m.total, 1))).frame(width: 90)
                Text(String(format: L("cleanup.move.progress"), m.to, m.done, m.total)).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                Button(L("dupes.stop")) { model.stopMoving() }
            } else if let t = model.trouble {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(t).lineLimit(2).textSelection(.enabled)
                    Button { model.trouble = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help(L("trouble.dismiss"))
                }
            } else if let n = model.notice {
                Text(n).foregroundStyle(.secondary).lineLimit(1)
            }
            if let text = model.indexingText {
                ProgressView().controlSize(.small)
                Text(text).foregroundStyle(.secondary).lineLimit(1)
            }
            if drives.notAnswering {
                Label(L("drive.notAnswering"), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).lineLimit(1)
                    .help(L("drive.notAnswering.help"))
            }
            // Tile size, beside the tiles (0.1.46: in the toolbar it pushed
            // the other buttons' names off).
            if model.viewMode != .list && model.viewMode != .preview && model.reviewIndex == nil && !model.showDupes {
                Image(systemName: "photo").font(.caption2).foregroundStyle(.secondary)
                Slider(value: $model.tileSize, in: 96...320)
                    .frame(width: 90)
                    .controlSize(.small)
                    .help(L("view.size"))
                Image(systemName: "photo").font(.callout).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: 46)
    }
}

/// "Macintosh HD › Users › Pictures › Kuwait": each folder shows its files
/// when clicked (0.1.47, the owner chose "clickable path at the bottom").
struct PathCrumbs: View {
    @ObservedObject var model: LibraryModel
    let path: String

    /// The folders of a path, as they are said ("Home", the drive's name…),
    /// each with its real place.
    static func crumbs(_ path: String) -> [(name: String, path: String)] {
        let dir = (path as NSString).deletingLastPathComponent
        let parts = placeParts(dir)
        var prefixes = ["/"]
        var cur = ""
        for c in dir.split(separator: "/") { cur += "/" + c; prefixes.append(cur) }
        let real = Array(prefixes.suffix(parts.count))
        let pad = parts.count - real.count
        return parts.enumerated().map { i, n in (n, i - pad >= 0 ? real[i - pad] : "/") }
    }

    var body: some View {
        let cs = Self.crumbs(path)
        HStack(spacing: 3) {
            ForEach(Array(cs.enumerated()), id: \.offset) { i, c in
                if i > 0 { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary) }
                Button(c.name) { model.follow(LibraryModel.inFolder(c.path), adding: false) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(String(format: L("path.show"), c.name))
            }
            Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary)
            Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
        }
        .help(path)
    }
}

struct ChoicesHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
