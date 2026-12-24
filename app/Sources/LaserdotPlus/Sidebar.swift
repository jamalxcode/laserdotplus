import AppKit
import LaserdotKit
import SwiftUI

/// The sidebar, as in Finder (the owner chose it from the Mac-like review):
/// where to look — everything plugged in, this Mac, each drive with its state,
/// fullness and an eject button —, and the place's saved views. Places only:
/// the tools are in the toolbar and the Tools menu (0.1.39, the review). Dropping files on a drive moves them there (undoable).
enum SidebarItem: Hashable {
    case everywhere, thisMac, drive(String), view(String)
}

struct Sidebar: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @ObservedObject var views: SavedViews
    @Environment(\.undoManager) private var undo
    /// This Mac's disk: total and free (read once, off the main thread).
    @State private var macSpace: (total: UInt64, free: UInt64)?

    private var selection: Binding<SidebarItem?> {
        Binding(get: {
            // Clean Up open: nothing chosen, so a click on any place goes back.
            if model.showDupes { return nil }
            if let v = model.activeView, views.views.contains(where: { $0.name == v }) { return .view(v) }
            switch model.place {
            case .everywhere: return .everywhere
            case .thisMac: return .thisMac
            case let .drive(name): return .drive(name)
            }
        }, set: { item in
            guard let item else { return }
            switch item {
            case .everywhere: model.showDupes = false; model.place = .everywhere
            case .thisMac: model.showDupes = false; model.place = .thisMac
            case let .drive(name):
                model.showDupes = false
                if let d = drives.drives.first(where: { $0.name == name }) { choose(d) } else { model.place = .drive(name) }
            case let .view(name):
                model.showDupes = false
                if let v = views.views.first(where: { $0.name == name }) { model.apply(v) }
            }
        })
    }

    var body: some View {
        List(selection: selection) {
            Section(L("sidebar.places")) {
                Label(L("place.everywhere"), systemImage: "square.stack.3d.up").tag(SidebarItem.everywhere)
                HStack(spacing: 6) {
                    Image(systemName: "laptopcomputer").foregroundStyle(Palette.place).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("place.thisMac")).lineLimit(1)
                        if let s = macSpace, s.total > 0 {
                            Text(Self.usedText(total: s.total, free: s.free)).font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            FullBar(total: s.total, free: s.free)
                        }
                    }
                }
                .tag(SidebarItem.thisMac)
            }
            if !drives.drives.isEmpty {
                Section(L("sidebar.drives")) {
                    ForEach(drives.drives, id: \.mount) { d in driveRow(d).tag(SidebarItem.drive(d.name)) }
                }
            }
            Section {
                ForEach(views.views, id: \.name) { v in
                    Label(v.name, systemImage: "bookmark")
                        .tag(SidebarItem.view(v.name))
                        .contextMenu { viewMenu(v) }
                }
                if views.views.isEmpty {
                    // What Saved is for (0.1.46: an empty section and a "+").
                    Text(L("views.emptyHint"))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(L("views.emptyHint"))
                        .selectionDisabled()
                }
            } header: {
                HStack {
                    Text(L("sidebar.saved"))
                    Spacer()
                    Button { model.saveViewPrompt() } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless)
                        .help(L("views.save.help"))
                        .disabled(model.text.isEmpty && model.pills.allSatisfy(\.isPlace))
                }
            }
            // The tools (0.1.47, the owner's redesign: in the sidebar, under the places).
            Section(L("sidebar.tools")) {
                tool(L("tools.compare"), "arrow.left.arrow.right") { model.showCompare = true }
                tool(L("cleanup.title"), "sparkles") { model.openCleanup(model.cleanupTab) }
                tool(L("health.title"), "waveform.path.ecg") { model.showHealth = true }
            }
        }
        .listStyle(.sidebar)
        .task {
            let space = await Task.detached(priority: .utility) { () -> (UInt64, UInt64)? in
                let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
                guard let t = v?.volumeTotalCapacity, let f = v?.volumeAvailableCapacityForImportantUsage else { return nil }
                return (UInt64(max(t, 0)), UInt64(max(f, 0)))
            }.value
            if let space { macSpace = (space.0, space.1) }
        }
        .onAppear { reloadViews() }
        .onChange(of: model.place) { _, _ in reloadViews() }
    }

    private func tool(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .selectionDisabled()
    }

    /// "994.7 GB used of 1 TB (99%)".
    static func usedText(total: UInt64, free: UInt64) -> String {
        let used = total - min(free, total)
        return String(format: L("drive.usedOf"), bytesText(used), bytesText(total), Int((Double(used) * 100 / Double(max(total, 1))).rounded()))
    }

    private func reloadViews() {
        var mount: String?
        if case let .drive(name) = model.place { mount = drives.drives.first { $0.name == name }?.mount }
        views.load(SavedViews.file(for: model.place, mount: mount, dbPath: model.engine.dbPath))
    }

    /// A drive that can't be searched yet does what it needs (unlock, open,
    /// index); a ready one is chosen.
    private func choose(_ d: Drive) {
        let p = Place.drive(d.name)
        switch d.state {
        case "locked": drives.unlock(d)
        case "detached":
            model.place = p // shown at once, with the hourglass, while it opens
            drives.attach(d)
        case "unindexed" where d.readOnly: drives.index(d)
        default: model.place = p
        }
    }

    private func driveRow(_ d: Drive) -> some View {
        HStack(spacing: 6) {
            Image(systemName: drives.isWaiting(d) ? "hourglass" : d.state == "locked" ? "lock.fill"
                  : !(d.detail ?? "").isEmpty ? "exclamationmark.triangle" : d.readOnly ? "lock" : "externaldrive")
                .foregroundStyle(Palette.place)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(d.name).lineLimit(1)
                    Spacer(minLength: 2)
                    status(d)
                }
                if d.indexing || drives.isWaiting(d) {
                    // Whole, on up to two lines (0.1.46: "Starting to ind…"),
                    // with how far and how long (0.1.47).
                    Text([drives.stateText(d), model.indexingDetail(under: d.mount) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                } else if d.state != "attached" {
                    Text(drives.stateText(d)).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                if d.totalBytes > 0 {
                    Text(Self.usedText(total: d.totalBytes, free: d.freeBytes)).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    FullBar(total: d.totalBytes, free: d.freeBytes)
                    if FullBar.isFull(total: d.totalBytes, free: d.freeBytes) && d.state == "attached" {
                        // Nearly full: its biggest folders, one click away (0.1.47).
                        Button(L("drive.full.show")) {
                            model.showDupes = false
                            model.place = .drive(d.name)
                            model.openCleanup(.space)
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                }
            }
            // Work going on shows in the icon (hourglass), the dot and the
            // words under the name: no spinner squeezing them (0.1.46).
            Button { drives.eject(d) } label: { Image(systemName: "eject") }
                .buttonStyle(.borderless)
                .help(L("drive.eject"))
        }
        .help(!(d.detail ?? "").isEmpty ? (d.detail ?? "")
              : d.totalBytes > 0 ? String(format: L("drive.space"), bytesText(d.freeBytes), bytesText(d.totalBytes)) : d.name)
        .contextMenu {
            Button(L("drive.about")) { drives.showInfo(d) }
            Divider()
            Button(L("drive.eject")) { drives.eject(d) }
            if d.state == "unindexed" { Button(L("drive.index")) { drives.index(d) } }
            if d.state == "locked" { Button(L("drive.unlock")) { drives.unlock(d) } }
        }
        // Files dropped on a drive move there, after a question (undoable).
        .dropDestination(for: URL.self) { urls, _ in
            let paths = urls.filter(\.isFileURL).map(\.path).filter { !$0.hasPrefix(d.mount + "/") }
            guard !paths.isEmpty else { return false }
            let a = NSAlert()
            a.messageText = String(format: L("drive.moveHere"), countText(paths.count, "file"), d.name)
            a.informativeText = L("drive.moveHere.help")
            a.addButton(withTitle: L("drive.moveHere.button"))
            a.addButton(withTitle: L("action.cancel"))
            guard a.runFront() == .alertFirstButtonReturn else { return false }
            model.moveInBackground(paths, to: URL(fileURLWithPath: d.mount), undo: undo)
            return true
        }
    }

    /// A green dot and "Indexed", or a spinner and "Indexing…" (0.1.47).
    @ViewBuilder private func status(_ d: Drive) -> some View {
        if d.indexing || drives.isWaiting(d) {
            ProgressView().controlSize(.mini)
        } else if d.state == "attached" {
            HStack(spacing: 3) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text(L("drive.indexed")).font(.caption2).foregroundStyle(.secondary)
            }
            .help(drives.stateText(d))
        }
    }

    @ViewBuilder private func viewMenu(_ v: SavedView) -> some View {
        Button(L("views.rename")) {
            if let n = SavedViews.askName(L("views.rename.title"), current: v.name) { views.rename(v.name, to: n) }
        }
        Button(L("views.moveUp")) { views.move(v.name, by: -1) }.disabled(views.views.first == v)
        Button(L("views.moveDown")) { views.move(v.name, by: 1) }.disabled(views.views.last == v)
        Divider()
        Button(L("views.remove")) { views.remove(v.name) }
    }
}

/// How full a disk is: a thin bar, red when nearly full (0.1.47).
struct FullBar: View {
    let total: UInt64
    let free: UInt64

    static func isFull(total: UInt64, free: UInt64) -> Bool {
        total > 0 && Double(total - min(free, total)) / Double(total) >= 0.9
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                Capsule().fill(Self.isFull(total: total, free: free) ? Color.red : Palette.place)
                    .frame(width: g.size.width * CGFloat(Double(total - min(free, total)) / Double(max(total, 1))))
            }
        }
        .frame(height: 4)
    }
}
