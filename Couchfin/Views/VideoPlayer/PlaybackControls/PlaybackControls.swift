//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension VideoPlayer {

    struct PlaybackControls: View {

        typealias ViewState = VideoPlayer.ViewState

        @Environment(\.accessibilityReduceMotion)
        private var reduceMotion

        @AdaptiveLayout
        private var viewLayout

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        private var isScrubbing: Bool {
            viewState.isScrubbing
        }

        @ContentBuilder
        private var supplementContent: some View {
            VideoPlayer.UIContainerViewController.SupplementContainerView()
                .frame(height: viewState.supplementHeight)
                .frame(
                    height: max(0, viewState.supplementVisibleHeight - viewState.systemInsets.bottom),
                    alignment: .top
                )
                .allowsHitTesting(viewState.visibleElements.contains(.supplements))
        }

        // MARK: body

        @ContentBuilder
        var body: some View {
            VideoPlayerControlsLayout(
                systemInsets: viewState.systemInsets,
                progressTrailingInset: viewState.progressTrailingInset,
                edgePadding: viewLayout.edgePadding,
                showsProgress: viewState.isPresentingProgress,
                showsSupplements: viewState.visibleElements.contains(.supplements),
                buttonsInsets: viewState.playbackButtonsInsets
            ) {
                Toolbar()
                    .frame(height: 50)
                    .isVisible(viewState.visibleElements.contains(.toolbar))
                    .enabled(viewState.visibleElements.contains(.toolbar))
                    .offset(y: reduceMotion || viewState.isPresentingControls ? 0 : -20)
            } buttons: {
                PlaybackButtons()
                    .isVisible(viewState.visibleElements.contains(.playbackButtons))
                    .enabled(viewState.visibleElements.contains(.playbackButtons))
            } progress: {
                PlaybackProgress()
                    .isVisible(viewState.isPresentingProgress)
                    .enabled(viewState.isPresentingProgress)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if viewState.isPresentingProgress {
                            EmptyHitTestView()
                        }
                    }
            } progressBackground: {
                Color.black
                    .mask(gradient: .linear) {
                        (location: 0, opacity: 0)
                        (location: 1, opacity: 0.5)
                    }
                    .isVisible(isScrubbing)
            } actions: {
                OverlayActions()
            } supplements: {
                supplementContent
            } toast: {
                // Couchfin: `ToastProxy` is an ObservableObject, which this view does not observe;
                // the slot does, so toasts show and hide on their own.
                ToastSlot(proxy: viewState.toastProxy)
            }
            .modifier(VideoPlayer.KeyCommandsModifier())
            .environmentObject(viewState.toastProxy)
            .animation(.linear(duration: 0.1), value: isScrubbing)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: viewState.presentation)
            .disabled(mediaSession.state == .error)
        }
    }

    /// Couchfin: shows the player's toast, observing the proxy directly.
    private struct ToastSlot: View {

        @Environment(\.accessibilityReduceMotion)
        private var reduceMotion

        @ObservedObject
        var proxy: ToastProxy

        @ContentBuilder
        var body: some View {
            ZStack {
                if proxy.isPresenting {
                    OverlayToastContent()
                        .environmentObject(proxy)
                        .transition(reduceMotion ? .opacity : .offset(y: -20).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: proxy.isPresenting)
        }
    }
}
