//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import AVFoundation
import Defaults
import FactoryKit
import SwiftUI

// Couchfin macOS player, M0 skeleton (PLAN.md §3b). The shared player root and container are
// UIKit (excluded on Mac). This shows the video and supports play/pause; controls, keyboard,
// menu commands, full screen and the player window arrive in M2.

struct VideoPlayer: View {

    @Injected(\.mediaPlayerManager)
    private var mediaPlayerManager

    @Router
    private var router

    @State
    private var viewState: ViewState = .init()

    let mediaSession: MediaSession

    @ContentBuilder
    var body: some View {
        GeometryReader { proxy in
            let videoSize = (mediaSession.player as? any VideoMediaPlayer)?.videoState.videoSize ?? .zero
            let layout = VideoLayout(videoSize: videoSize, viewportSize: proxy.size, behavior: .fit)

            ZStack {
                Color.black

                if let player = mediaSession.player as? any VideoMediaPlayer {
                    player.videoPlayerBody(layout: layout)
                        .eraseToAnyView()
                        .accessibilityHidden(true)
                }
            }
        }
        .ignoresSafeArea()
        .environment(viewState)
        .contentShape(Rectangle())
        .onTapGesture {
            mediaSession.togglePlayPause()
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            mediaSession.togglePlayPause()
            return .handled
        }
        .onKeyPress(.escape) {
            mediaPlayerManager.stop()
            router.dismiss()
            return .handled
        }
        .onAppear {
            if mediaSession.player == nil, mediaSession.state != .stopped {
                mediaSession.attach(player: Defaults[.VideoPlayer.mediaPlayerType].makePlayer())
            }
        }
    }
}

/// Stand-in for the iOS player container that `VideoPlayer.ViewState` talks to.
/// The Mac player has no supplement drawer yet (M2).
extension VideoPlayer {

    @MainActor
    final class UIContainerViewController {

        let presentedViewController: AnyObject? = nil

        func focusSupplementContent() {}
        func cancelSupplementPan() {}
        func presentSupplementContainer(_ didPresent: Bool) {}
    }
}

// MARK: - AVPlayer surface (Shared/Views/VideoPlayer/Components/AVVideoPlayerView.swift)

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
