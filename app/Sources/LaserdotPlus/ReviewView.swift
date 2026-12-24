import LaserdotKit
import SwiftUI

/// Review mode, the quick way through a drive: the results one at a time,
/// full-window. K keeps and goes on, T (or Delete) puts it in the Trash now
/// (Edit ▸ Undo brings it back) and goes on, Space plays a video right here
/// (other files open in Quick Look), M marks it to move (into the clean-up
/// tray), ← → step, Esc closes.
struct ReviewView: View {
    @ObservedObject var model: LibraryModel
    @FocusState private var focused: Bool
    @Environment(\.undoManager) private var undo
    /// The video playing in place, if any (stops when the file changes).
    @State private var playing: String?

    var body: some View {
        VStack(spacing: 10) {
            if let i = model.reviewIndex, model.reviewItems.indices.contains(i) {
                let h = model.reviewItems[i]
                ModeHeader(symbol: model.sweep != nil ? "questionmark.square.dashed" : "rectangle.stack.badge.play",
                           title: model.sweep != nil ? L("sweep.title") : L("review.start"),
                           detail: String(format: L("review.position"), i + 1, model.sweep?.count ?? Int(model.total)),
                           done: { model.reviewIndex = nil }) { EmptyView() }
                // The preview takes the room left: the buttons always show.
                GeometryReader { g in
                    let edge = max(120, min(g.size.width, g.size.height - (h.kind == "video" ? 90 : 0)))
                    VStack(spacing: 8) {
                        if h.kind == "video", playing == h.path {
                            InlinePlayer(path: h.path) {
                                playing = nil
                                model.quickLook()
                            }
                            .frame(width: edge, height: edge * 0.92 + 68)
                        } else if h.kind == "video" {
                            ScrubThumb(path: h.path, size: edge, version: "\(h.modified).\(h.size)")
                                .overlay {
                                    Button { playing = h.path } label: {
                                        Image(systemName: "play.circle.fill").font(.system(size: 56))
                                            .foregroundStyle(.white, .black.opacity(0.45))
                                    }
                                    .buttonStyle(.plain)
                                    .help(L("review.play.help"))
                                }
                            FrameStrip(path: h.path, count: 10, height: 60)
                        } else {
                            FileIcon(path: h.path, size: edge, thumbnail: true, version: "\(h.modified).\(h.size)")
                        }
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 4) {
                    Text(h.name).font(.title3.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Text(([kindText(h.kind), bytesText(h.size), dateText(h.modified)] + h.badges).joined(separator: " · "))
                        .foregroundStyle(.secondary).lineLimit(1)
                    Text(whereText(h.path)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    let suggestion = model.suggestedName(h)
                    if let s = suggestion {
                        Button { model.rename(h, to: s, undo: undo) } label: {
                            Label(String(format: L("sweep.renameTo"), s), systemImage: "character.cursor.ibeam")
                        }
                        .help(L("sweep.rename.help"))
                        if model.sweep != nil, (model.sweep?.count ?? 0) > 1 {
                            Button(L("sweep.renameAll")) { model.renameAllSuggestions(undo: undo) }
                                .help(L("sweep.renameAll.help"))
                        }
                    } else if model.sweep != nil, model.details?.path == h.path {
                        // Why there is no new name (0.1.41: Rename All and "R rename"
                        // showed with nothing to rename to).
                        Text(L("sweep.noSuggestion")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 12) {
                    Button { model.reviewStep(-1) } label: { Label(L("review.previous"), systemImage: "chevron.left") }
                    decision(L("review.keep"), "K", nil, h)
                    Button(role: .destructive) { model.reviewTrash(undo: undo) } label: {
                        Text("\(L("review.trash"))  T").frame(minWidth: 90)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help(L("review.trash.help"))
                    decision(L("review.move"), "M", .move, h)
                    Button { model.reviewStep(1) } label: { Label(L("review.next"), systemImage: "chevron.right") }
                }
                .controlSize(.large)
                Text(model.suggestedName(h) != nil ? L("review.keys.rename") : L("review.keys"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .windowBackgroundColor))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { model.reviewStep(-1); return .handled }
        .onKeyPress(.rightArrow) { model.reviewStep(1); return .handled }
        .onKeyPress(.space) { playOrLook(); return .handled }
        .onKeyPress(.delete) { model.reviewTrash(undo: undo); return .handled }
        .onKeyPress(.deleteForward) { model.reviewTrash(undo: undo); return .handled }
        .onChange(of: model.reviewIndex) { playing = nil }
        .onKeyPress(.escape) { model.reviewIndex = nil; return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "ktmrKTMR")) { press in
            switch press.characters.lowercased() {
            case "r":
                if let i = model.reviewIndex, model.reviewItems.indices.contains(i) {
                    let h = model.reviewItems[i]
                    if let s = model.suggestedName(h) { model.rename(h, to: s, undo: undo) }
                }
            case "k": model.reviewDecide(nil)
            case "t": model.reviewTrash(undo: undo)
            default: model.reviewDecide(.move)
            }
            return .handled
        }
    }

    /// Space: a video plays here (Space again stops it); anything else opens
    /// in Quick Look.
    private func playOrLook() {
        guard let i = model.reviewIndex, model.reviewItems.indices.contains(i) else { return }
        let h = model.reviewItems[i]
        if h.kind == "video" {
            playing = playing == h.path ? nil : h.path
        } else {
            model.quickLook()
        }
    }

    private func decision(_ title: String, _ key: String, _ action: TrayAction?, _ h: Hit) -> some View {
        let marked = model.tray[h.path]?.action
        let on = action == nil ? marked == nil : marked == action
        return Button {
            model.reviewDecide(action)
        } label: {
            Text("\(title)  \(key)")
                .frame(minWidth: 90)
        }
        .buttonStyle(.borderedProminent)
        .tint(on ? (action == .trash ? Color.red : action == .move ? Color.orange : Color.accentColor) : Color.gray)
    }
}

/// The clean-up tray, under the files while it holds something.
struct TrayBar: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo
    /// The video playing in place, if any (stops when the file changes).
    @State private var playing: String?
    @State private var showList = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray.full")
            // "1 file for the Trash · 30 bytes" (0.1.41: "(1 to the Trash, 0 to move)" wrapped).
            Text(model.traySummary).monospacedDigit().lineLimit(1)
            Spacer()
            Button(L("tray.show")) { showList.toggle() }
                .popover(isPresented: $showList) { TrayList(model: model) }
            Button(L("tray.clear")) { model.clearTray() }
            Button(model.trayApplyTitle) { model.applyTray(undo: undo) }
                .buttonStyle(.borderedProminent)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.10))
    }
}

/// What the tray holds, with a way to take each out.
struct TrayList: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        let items = model.tray.values.sorted { $0.hit.name < $1.hit.name }
        List {
            ForEach(items, id: \.hit.path) { item in
                HStack {
                    Image(systemName: item.action == .trash ? "trash" : "folder")
                        .foregroundStyle(item.action == .trash ? Color.red : Color.orange)
                    FileIcon(path: item.hit.path, size: 18)
                    Text(item.hit.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(bytesText(item.hit.size)).foregroundStyle(.secondary).monospacedDigit()
                    Button { model.unmark([item.hit.path]) } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless)
                }
            }
        }
        .frame(width: 460, height: 320)
    }
}
