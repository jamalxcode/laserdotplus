import AppKit
import AVKit
import ImageIO
import LaserdotKit
import SwiftUI

/// Preview (0.1.48, the owner's redesign: "a large preview, playable videos
/// and browsable thumbnails"): the chosen file big in the middle — a picture
/// (double-click for full size, to see if it is sharp), a video that plays,
/// else its icon — and a strip of the files under it; ← → step through them.
/// Pictures are read off the main thread and kept in memory only.
struct PreviewView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.undoManager) private var undo

    private var current: Hit? { model.selectedHits.first ?? model.results.first }

    var body: some View {
        VStack(spacing: 8) {
            if let h = current {
                stage(h)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85)))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topLeading) {
                        Text(h.name).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(.black.opacity(0.6)))
                            .foregroundStyle(.white)
                            .padding(10)
                    }
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 6) {
                            corner("info.circle", L("inspector.toggle")) { model.showInspector.toggle() }
                            corner("arrow.up.left.and.arrow.down.right", L("action.quickLook")) { model.quickLook() }
                        }
                        .padding(10)
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                Filmstrip(model: model, current: h.path)
                    .frame(height: 112)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onAppear {
            if model.selection.isEmpty, let first = model.results.first { model.selectOne(first.path) }
        }
    }

    @ViewBuilder private func stage(_ h: Hit) -> some View {
        if h.kind == "video" {
            MoviePlayer(path: h.path).id(h.path)
        } else if h.kind == "image" {
            ZoomImage(path: h.path, version: "\(h.modified).\(h.size)").id(h.path)
        } else {
            FileIcon(path: h.path, size: 360, thumbnail: !h.isDir, version: "\(h.modified).\(h.size)")
                .onTapGesture(count: 2) { model.open([h]) }
        }
    }

    private func corner(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.white)
                .padding(6).background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.55)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func step(_ by: Int) {
        guard let h = current, let i = model.results.firstIndex(where: { $0.path == h.path }) else { return }
        let j = i + by
        guard model.results.indices.contains(j) else { return }
        model.selectOne(model.results[j].path)
    }
}

/// The files in a row under the preview: the chosen one outlined; ‹ › step.
struct Filmstrip: View {
    @ObservedObject var model: LibraryModel
    let current: String

    var body: some View {
        HStack(spacing: 6) {
            arrow("chevron.left", -1)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(model.results, id: \.path) { h in
                            thumb(h).id(h.path)
                                .onTapGesture(count: 2) { model.open([h]) }
                                .onTapGesture { model.selectOne(h.path) }
                                .contextMenu { FileMenu(model: model, hits: model.targets(h.path), undo: nil) }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onChange(of: current) { _, p in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(p, anchor: .center) } }
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
            arrow("chevron.right", 1)
        }
        .padding(.horizontal, 10)
    }

    private func thumb(_ h: Hit) -> some View {
        let on = h.path == current
        return ZStack(alignment: .bottomTrailing) {
            FileIcon(path: h.path, size: 96, thumbnail: h.kind == "image" || h.kind == "video" || h.kind == "document",
                     version: "\(h.modified).\(h.size)")
                .frame(width: 128, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            if let ms = h.durationMs, h.kind == "video" {
                Text(durationText(Double(ms) / 1000)).font(.caption2.monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 4).background(Capsule().fill(.black.opacity(0.65))).padding(4)
            }
        }
        .overlay(alignment: .bottomLeading) { CopiesTag(count: model.copies[h.path]).padding(4) }
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Color.accentColor : Color.clear, lineWidth: 3))
        .help(h.name)
    }

    private func arrow(_ symbol: String, _ by: Int) -> some View {
        Button {
            guard let i = model.results.firstIndex(where: { $0.path == current }) else { return }
            let j = i + by
            if model.results.indices.contains(j) { model.selectOne(model.results[j].path) }
        } label: {
            Image(systemName: symbol).font(.title3).frame(width: 26, height: 60)
        }
        .buttonStyle(.bordered)
    }
}

/// "2 copies": the file is also somewhere else, same name and size (0.1.48).
struct CopiesTag: View {
    let count: Int?

    var body: some View {
        if let n = count, n > 0 {
            Text(String(format: L("copies.tag"), n + 1))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Capsule().fill(Color.orange))
                .help(L("copies.help"))
        }
    }
}

/// A picture to fit, read off the main thread; double-click shows it at full
/// size (scroll to move around), double-click again to fit (0.1.48).
struct ZoomImage: View {
    let path: String
    let version: String
    @State private var fit: NSImage?
    @State private var full: NSImage?
    @State private var zoomed = false

    var body: some View {
        GeometryReader { g in
            Group {
                if zoomed, let full {
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: full)
                            .resizable()
                            .frame(width: full.size.width, height: full.size.height)
                    }
                } else if let fit {
                    Image(nsImage: fit).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: g.size.width, height: g.size.height)
                } else {
                    ProgressView().frame(width: g.size.width, height: g.size.height)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if zoomed { zoomed = false; return }
                zoomed = true
                if full == nil {
                    let p = path
                    Task {
                        let img = await Task.detached(priority: .userInitiated) { Self.load(p, edge: nil) }.value
                        if zoomed { full = img }
                    }
                }
            }
            .help(L(zoomed ? "preview.zoomOut" : "preview.zoomIn"))
            .task(id: version) {
                let p = path
                let edge = Int(max(g.size.width, g.size.height) * (NSScreen.main?.backingScaleFactor ?? 2))
                fit = await Task.detached(priority: .userInitiated) { Self.load(p, edge: max(edge, 800)) }.value
            }
        }
    }

    /// The picture, at most `edge` pixels on its long side (nil: whole), its
    /// size in points so one pixel is one screen pixel when zoomed.
    nonisolated static func load(_ path: String, edge: Int?) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        var opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true]
        if let edge { opts[kCGImageSourceThumbnailMaxPixelSize] = edge } else {
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
            let w = props?[kCGImagePropertyPixelWidth] as? Int ?? 4000
            let h = props?[kCGImagePropertyPixelHeight] as? Int ?? 4000
            opts[kCGImageSourceThumbnailMaxPixelSize] = max(w, h)
        }
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let scale = edge == nil ? 2.0 : 1.0
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
    }
}

/// A video that plays in place (it does not start by itself).
struct MoviePlayer: View {
    let path: String
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player { VideoPlayer(player: player) } else { Color.clear }
        }
        .onAppear { player = AVPlayer(url: URL(fileURLWithPath: path)) }
        .onDisappear { player?.pause(); player = nil }
    }
}
