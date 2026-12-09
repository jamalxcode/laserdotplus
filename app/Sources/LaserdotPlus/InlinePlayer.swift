import AVKit
import SwiftUI

/// A video playing in place (review mode, Space). macOS's own player, with
/// its controls; it starts at once and nothing about it is kept anywhere.
/// A format macOS can't play (MKV, AVI…) says so: `unplayable` is called and
/// the caller opens Quick Look instead.
struct InlinePlayer: NSViewRepresentable {
    let path: String
    var unplayable: () -> Void = {}

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        load(into: view)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if (view.player?.currentItem?.asset as? AVURLAsset)?.url.path != path {
            view.player?.pause()
            load(into: view)
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }

    private func load(into view: AVPlayerView) {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        view.player = player
        let unplayable = self.unplayable
        // Asked off the main thread: the answer reads the file.
        Task {
            let ok = (try? await asset.load(.isPlayable)) ?? false
            await MainActor.run {
                guard view.player === player else { return }
                if ok { player.play() } else { unplayable() }
            }
        }
    }
}
