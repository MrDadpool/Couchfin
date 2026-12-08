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

// Couchfin macOS player (PLAN.md §3b). The shared player root and container are UIKit (excluded on
// Mac), so the Mac has its own: video, a control bar that hides while playing, keyboard shortcuts
// and full screen. It lives in its own window (`MacPlayerWindow`).

struct VideoPlayer: View {

    @Injected(\.mediaPlayerManager)
    private var mediaPlayerManager

    @Environment(\.dismissWindow)
    private var dismissWindow

    @State
    private var viewState: ViewState = .init()
    @State
    private var areControlsVisible = true
    @State
    private var hideControlsTask: Task<Void, Never>?
    @State
    private var window: NSWindow?
    @State
    private var isFullScreen = false

    let mediaSession: MediaSession

    private var isPlaying: Bool {
        mediaSession.playbackRequestStatus == .playing
    }

    @ContentBuilder
    var body: some View {
        ZStack {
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
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                toggleFullScreen()
            }
            .onTapGesture {
                mediaSession.togglePlayPause()
            }

            if mediaSession.activity != nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .allowsHitTesting(false)
            }

            MacPlayerControls(
                isFullScreen: isFullScreen,
                toggleFullScreen: toggleFullScreen,
                close: close
            )
            .opacity(areControlsVisible ? 1 : 0)
            .allowsHitTesting(areControlsVisible)
            .animation(.easeInOut(duration: 0.2), value: areControlsVisible)
        }
        .ignoresSafeArea()
        .background(WindowReader(window: $window))
        .environment(viewState)
        .environment(mediaSession)
        .navigationTitle(mediaSession.item.displayTitle)
        .onContinuousHover { phase in
            if case .active = phase {
                showControls()
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            mediaSession.togglePlayPause()
            showControls()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            mediaSession.seek(by: .seconds(-10))
            showControls()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            mediaSession.seek(by: .seconds(10))
            showControls()
            return .handled
        }
        .onKeyPress("f") {
            toggleFullScreen()
            return .handled
        }
        .onKeyPress(.escape) {
            if isFullScreen {
                toggleFullScreen()
            } else {
                close()
            }
            return .handled
        }
        .onChange(of: isPlaying, initial: true) {
            showControls()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { notification in
            if notification.object as? NSWindow === window {
                isFullScreen = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { notification in
            if notification.object as? NSWindow === window {
                isFullScreen = false
            }
        }
        .onAppear {
            if mediaSession.player == nil, mediaSession.state != .stopped {
                mediaSession.attach(player: Defaults[.VideoPlayer.mediaPlayerType].makePlayer())
            }
        }
    }

    /// Shows the controls; while playing they hide again after 3 seconds without mouse movement.
    private func showControls() {
        areControlsVisible = true
        hideControlsTask?.cancel()

        guard isPlaying else { return }

        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, isPlaying else { return }

            areControlsVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func toggleFullScreen() {
        window?.toggleFullScreen(nil)
    }

    private func close() {
        mediaPlayerManager.stop()
        dismissWindow(id: MacPlayerWindow.windowID)
    }
}

/// The player window. Shows whatever is playing; closing it stops playback.
struct MacPlayerWindow: View {

    static let windowID = "player"
    /// `NavigationRoute.videoPlayer(session:)`, which opens this window on Mac instead of a full-screen cover.
    static let routeID = "videoPlayer"

    @Injected(\.mediaPlayerManager)
    private var mediaPlayerManager

    @Environment(\.dismissWindow)
    private var dismissWindow

    @ContentBuilder
    var body: some View {
        ZStack {
            Color.black

            if let session = mediaPlayerManager.currentSession {
                VideoPlayer(mediaSession: session)
                    .id(session.id)
            }
        }
        .frame(minWidth: 480, minHeight: 270)
        .preferredColorScheme(.dark)
        .onChange(of: mediaPlayerManager.currentSession == nil) { _, isEmpty in
            if isEmpty {
                dismissWindow(id: Self.windowID)
            }
        }
        .onDisappear {
            if mediaPlayerManager.currentSession != nil {
                mediaPlayerManager.stop()
            }
        }
    }
}

/// Gives SwiftUI the `NSWindow` a view is in (full screen and its notifications).
private struct WindowReader: NSViewRepresentable {

    @Binding
    var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            window = view.window
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if nsView.window !== window {
            DispatchQueue.main.async {
                window = nsView.window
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
