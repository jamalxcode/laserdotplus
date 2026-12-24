import LaserdotKit
import SwiftUI

/// The contact sheet: one row per file — a strip of eight frames for a
/// video (to tell films apart at a glance), the picture for a photo, the
/// icon otherwise — with its name and details. Frames load only for rows
/// that stay on screen, a few at a time.
struct ContactSheet: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo

    var body: some View {
        // Pictures and videos only (0.1.41: documents and folders were mixed
        // in); a line says how many others the list shows.
        let all = Array(model.results.enumerated())
        let media = all.filter { Self.isMedia($0.element) }
        let others = all.count - media.count
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(media, id: \.element.path) { i, h in
                    sheetRow(i, h).onAppear { model.reached(h) }
                }
                if others > 0 {
                    HStack(spacing: 8) {
                        Text(String(format: L(media.isEmpty ? "sheet.noMedia" : "sheet.others"), countText(others, "item")))
                            .foregroundStyle(.secondary)
                        Button(L("sheet.showList")) { model.viewMode = .list }.buttonStyle(.link)
                    }
                    .font(.callout)
                    .padding(8)
                    .onAppear { if let h = all.last?.element { model.reached(h) } }
                }
                if model.canLoadMore {
                    Button(L("results.more")) { model.loadMore() }.padding(8)
                }
            }
            .padding(8)
            .marqueeSelect(model)
        }
    }

    static func isMedia(_ h: Hit) -> Bool { h.kind == "video" || h.kind == "image" }

    private func sheetRow(_ i: Int, _ h: Hit) -> some View {
        let selected = model.selection.contains(h.path)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                nameText(h).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text(whyText(h) ?? h.badges.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(bytesText(h.size)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if h.kind == "video" {
                FrameStrip(path: h.path, count: 8, height: model.tileSize * 0.45)
            } else {
                FileIcon(path: h.path, size: model.tileSize * 0.45, thumbnail: h.kind == "image" || h.kind == "document", version: "\(h.modified).\(h.size)")
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.06)))
        .contentShape(Rectangle())
        .contextMenu { FileMenu(model: model, hits: model.targets(h.path), undo: undo) }
        .tileFrame(h.path)
    }
}

/// `count` frames across a video, side by side.
struct FrameStrip: View {
    let path: String
    let count: Int
    let height: CGFloat
    @State private var frames: [Int: NSImage] = [:]
    @State private var framesFor = ""

    var body: some View {
        // Each frame gets an equal share of the row's width: never wider.
        GeometryReader { g in
            let w = max(10, (g.size.width - CGFloat(count - 1) * 3) / CGFloat(count))
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { i in
                    ZStack {
                        Rectangle().fill(Color.secondary.opacity(0.12))
                        if framesFor == path, let img = frames[i] {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: w, height: height)
                        }
                    }
                    .frame(width: w, height: height)
                    .clipped()
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: path) {
            frames = [:]
            framesFor = path
            try? await Task.sleep(nanoseconds: 200_000_000) // not for rows passing by
            for i in 0..<count {
                if Task.isCancelled { return }
                let at = (Double(i) + 0.5) / Double(count)
                if let img = await VideoFrames.frame(path, at: at, edge: max(80, height * 1.6)), !Task.isCancelled {
                    frames[i] = img
                }
            }
        }
    }
}
