//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import SwiftUI

/// Couchfin: macOS host for `AVMediaPlayer`'s layer, the AppKit twin of
/// Shared/Views/VideoPlayer/Components/AVVideoPlayerView.swift.
struct AVVideoPlayerView: View {

    let player: AVMediaPlayer
    let layout: VideoPlayer.VideoLayout

    @ContentBuilder
    var body: some View {
        PlayerSurface(player: player)
            .frame(width: layout.renderSize.width, height: layout.renderSize.height)
            .scaleEffect(layout.renderScale)
            .offset(layout.renderOffset)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    /// The engine owns the layer so playback and PiP can continue while the surface is unmounted.
    private struct PlayerSurface: NSViewRepresentable {

        let player: AVMediaPlayer

        func makeNSView(context: Context) -> SurfaceView {
            SurfaceView(player: player)
        }

        func updateNSView(_ nsView: SurfaceView, context: Context) {}
    }

    final class SurfaceView: NSView {

        private let player: AVMediaPlayer

        init(player: AVMediaPlayer) {
            self.player = player
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(player.playerLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            player.playerLayer.frame = bounds
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()

            guard let window else { return }

            player.videoSurfaceDidMove(to: window)
        }
    }
}
