import AppKit
import LaserdotKit
import SwiftUI

/// One row of a clean-up list.
struct CleanRow: Identifiable, Equatable {
    let path: String
    let size: UInt64
    let note: String
    let isDir: Bool
    var id: String { path }
}

/// The clean-up lists (Junk, Big & Old, Broken, Unwanted) as macOS's own
/// table: rows of one fixed height, made only as they scroll into view (the
/// owner's hang report: a SwiftUI list of tens of thousands of finds measured
/// every row's height on the main thread for two minutes). The box ticks a
/// file; choosing a row shows it in the inspector; right-click reveals it.
struct CleanupTable: View {
    @ObservedObject var model: LibraryModel
    let rows: [CleanRow]
    let isChosen: (String) -> Bool
    let toggle: (String) -> Void
    @State private var picked: String?

    var body: some View {
        Table(rows, selection: $picked) {
            TableColumn("") { r in
                Toggle("", isOn: Binding(get: { isChosen(r.path) }, set: { _ in toggle(r.path) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(L("cleanup.tick.help"))
            }
            .width(22)
            TableColumn(L("column.name")) { r in
                HStack(spacing: 6) {
                    FileIcon(path: r.path, size: 18, thumbnail: !r.isDir)
                    Text((r.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
            }
            .width(min: 140, ideal: 280)
            TableColumn(L("column.where")) { r in
                Text(whereText(r.path)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(friendlyPath(r.path))
            }
            .width(min: 60, ideal: 200)
            TableColumn(L("column.why")) { r in
                // Short reasons, whole on hover (0.1.46: "Video in a folder of pictu…").
                Text(r.note).foregroundStyle(.secondary).lineLimit(1).help(r.note)
            }
            .width(min: 60, ideal: 200)
            TableColumn(L("column.size")) { r in
                Text(r.isDir ? "" : bytesText(r.size)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 80)
        }
        .alternatingRowBackgrounds(.disabled)
        .onChange(of: picked) { _, p in
            guard let p, let r = rows.first(where: { $0.path == p }) else { return }
            model.inspect(p, size: r.size)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let p = ids.first {
                Button(isChosen(p) ? L("cleanup.untick") : L("cleanup.tick")) { toggle(p) }
                Button(L("action.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
            }
        } primaryAction: { ids in
            // Double-click (or Return): open it, as in the files list.
            let hits = ids.compactMap { p in rows.first { $0.path == p }.map { Hit(path: p, kind: Palette.kind(ofExtension: (p as NSString).pathExtension), size: $0.size) } }
            model.open(hits)
        }
        // Space ticks the chosen row, as a checkbox list does.
        .onKeyPress(.space) {
            guard let p = picked else { return .ignored }
            toggle(p)
            return .handled
        }
    }
}
