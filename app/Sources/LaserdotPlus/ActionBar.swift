import AppKit
import LaserdotKit
import SwiftUI

/// The row of things to do with the chosen files, under them (0.1.47, the
/// owner's redesign: "Keep, Rename, Find Similar, Compare, Mark for Review,
/// Trash"). Each button says its key (K R F C M T, pressed when no text box
/// has the keyboard) and, for several files, how many and how big ("Trash 12
/// (48 MB)"), so it is clear what will happen.
struct ActionBar: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo
    @State private var monitor: Any?

    var body: some View {
        let hits = model.selectedHits
        let files = hits.filter { !$0.isDir }
        let many = hits.count > 1
        let what = many ? String(format: L("act.howMany"), hits.count, bytesText(hits.reduce(0) { $0 + $1.size })) : ""
        HStack(spacing: 8) {
            button(L("act.keep"), "checkmark", "K", tint: .green) { keep(hits) }
                .help(L("act.keep.help"))
                .disabled(!hits.contains { model.tray[$0.path] != nil })
            button(L("act.rename"), "pencil", "R") { if let h = hits.first { model.renamePrompt(h, undo: undo) } }
                .disabled(hits.count != 1)
            if hits.count == 1, let h = files.first {
                Menu {
                    ForEach(LibraryModel.similarWays(h), id: \.self) { way in
                        Button(L("similar.by." + way)) { model.findSimilar(h, by: way) }
                    }
                } label: {
                    Label(L("action.similar") + "  F", systemImage: "magnifyingglass")
                }
                .fixedSize()
                .help(L("similar.help"))
            } else {
                button(L("action.similar"), "magnifyingglass", "F") {}
                    .disabled(true)
            }
            button(L("act.compare"), "square.on.square", "C") { model.comparing = Array(files.prefix(6)) }
                .help(L("act.compare.help"))
                .disabled(files.count < 2)
            button(L("act.mark") + (many ? " " + what : ""), "star", "M") { model.mark(hits, .trash) }
                .help(L("act.mark.help"))
                .disabled(hits.isEmpty || hits.allSatisfy { model.tray[$0.path] != nil })
            Spacer(minLength: 4)
            button(L("action.trash") + (many ? " " + what : ""), "trash", "T", tint: .red) { model.trash(hits, undo: undo) }
                .disabled(hits.isEmpty)
        }
        .controlSize(.regular)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .onAppear { listen() }
        .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
    }

    private func button(_ title: String, _ symbol: String, _ key: String, tint: Color? = nil,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(tint ?? .primary)
                Text(title).lineLimit(1)
                Text(key).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.secondary.opacity(0.5)))
            }
        }
        .fixedSize()
    }

    /// Keep: out of the tray, then on to the next file.
    private func keep(_ hits: [Hit]) {
        model.unmark(hits.map(\.path))
        if hits.count == 1, let h = hits.first,
           let i = model.results.firstIndex(where: { $0.path == h.path }), i + 1 < model.results.count {
            model.selectOne(model.results[i + 1].path)
        }
    }

    /// The letters work when no text box has the keyboard (typing in the
    /// search box stays typing), outside Review and Clean Up.
    private func listen() {
        guard monitor == nil else { return }
        let model = self.model
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard model.reviewIndex == nil, !model.showDupes, !model.selection.isEmpty,
                  e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  let win = e.window, win.isKeyWindow, win.attachedSheet == nil,
                  !(win.firstResponder is NSText),
                  let c = e.charactersIgnoringModifiers?.lowercased(), c.count == 1 else { return e }
            let hits = model.selectedHits
            let files = hits.filter { !$0.isDir }
            switch c {
            case "k" where hits.contains { model.tray[$0.path] != nil }: keep(hits)
            case "r" where hits.count == 1: model.renamePrompt(hits[0], undo: undo)
            case "f" where hits.count == 1 && files.count == 1:
                if let way = LibraryModel.similarWays(files[0]).first { model.findSimilar(files[0], by: way) }
            case "c" where files.count >= 2: model.comparing = Array(files.prefix(6))
            case "m" where !hits.isEmpty: model.mark(hits, .trash)
            case "t" where !hits.isEmpty: model.trash(hits, undo: undo)
            default: return e
            }
            return nil
        }
    }
}

/// Up to six chosen files side by side, big, with their facts (Compare).
struct FilesCompareView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(String(format: L("act.compare.title"), model.comparing.count)).font(.headline)
                Spacer()
                Button(L("dupes.compare.quickLook")) {
                    QuickLook.shared.toggle(model.comparing.map { URL(fileURLWithPath: $0.path) }, at: 0)
                }
                Button(L("action.done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(model.comparing, id: \.path) { h in
                        let marked = model.tray[h.path] != nil
                        VStack(alignment: .leading, spacing: 6) {
                            Group {
                                if h.kind == "video" {
                                    ScrubThumb(path: h.path, size: 260, version: "\(h.modified).\(h.size)")
                                } else {
                                    FileIcon(path: h.path, size: 260, thumbnail: true, version: "\(h.modified).\(h.size)")
                                }
                            }
                            .frame(width: 270, height: 200)
                            Text(h.name).font(.callout.weight(.semibold)).lineLimit(2)
                            Text(whereText(h.path)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            Text((h.badges + [bytesText(h.size)]).joined(separator: " · ")).font(.caption).lineLimit(2)
                            Text(String(format: L("bar.modified"), dateText(h.modified))).font(.caption).foregroundStyle(.secondary)
                            Button {
                                if marked { model.unmark([h.path]) } else { model.mark([h], .trash) }
                            } label: {
                                Label(marked ? L("act.unmark") : L("act.mark"), systemImage: marked ? "star.fill" : "star")
                            }
                        }
                        .frame(width: 270)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(marked ? Color.red : Color.secondary.opacity(0.3), lineWidth: marked ? 2 : 1))
                    }
                }
                .padding(4)
            }
        }
        .padding(16)
        .frame(minWidth: 620, minHeight: 420)
    }
}
