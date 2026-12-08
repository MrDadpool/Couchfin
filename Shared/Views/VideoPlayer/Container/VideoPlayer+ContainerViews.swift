//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

// Couchfin: the SwiftUI views hosted by `VideoPlayer.UIContainerViewController`, split out of
// VideoPlayer+Container.swift. iOS and tvOS only (excluded from the Mac target like that file).

extension VideoPlayer.UIContainerViewController {

    struct LayoutEnvironment: ViewModifier {

        @Environment(ViewState.self)
        private var viewState

        @ContentBuilder
        func body(content: Content) -> some View {
            content
                .layoutContainer(size: viewState.layoutSize)
        }
    }

    // MARK: - Views

    struct PlayerContainerView: View {

        @Environment(ViewState.self)
        private var viewState

        #if os(iOS)
        @Environment(MediaSession.self)
        private var mediaSession

        @AccessibilityFocusState
        private var isAccessibilityFocused: Bool

        @State
        private var announcedSeconds: Duration = .zero

        @Environment(\.accessibilityVoiceOverEnabled)
        private var isVoiceOverRunning
        #endif

        let player: (VideoPlayer.VideoLayout) -> AnyView
        let videoSize: () -> CGSize

        private var shouldPresentDimOverlay: Bool {
            !viewState.isTabletop && viewState.visibleElements.contains(.dimming)
        }

        #if os(iOS)
        private var isPresentingOverlay: Bool {
            viewState.presentation != .hidden
        }

        private var accessibilityValue: String {
            announcedSeconds.spokenPosition(of: mediaSession.item.runtime)
        }
        #endif

        @ContentBuilder
        var body: some View {
            VideoPlayer.VideoViewport(videoSize: videoSize) { videoLayout in
                player(videoLayout)
            }
            #if os(iOS)
            .overlay {
                    Color.black
                        .opacity(shouldPresentDimOverlay ? 0.5 : 0.0)
                        .accessibilityHidden(true)
                }
            #endif
                .overlay {
                Group {
                    if viewState.isPresentingFullScreenSupplement {
                        Color.black.opacity(0.8)
                    } else {
                        EasedGradient(
                            colors: [.clear, .black],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    }
                }
                .isVisible(shouldPresentDimOverlay)
                .accessibilityHidden(true)
            }
            .allowsHitTesting(false)
            #if os(iOS)
            .overlay {
                VideoZoomBorder(isVisible: viewState.zoom.isFillBorderPresented)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L10n.video, isEnabled: !mediaSession.isRemotePlayback)
            .accessibilityLabel(L10n.unlockPlaybackControls, isEnabled: viewState.isGestureLocked)
            .accessibilityValue(accessibilityValue)
            .accessibilityHint(viewState.isGestureLocked ? .empty : L10n.playbackControlsAccessibilityHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("videoSurfaceControlsToggle")
            .accessibilityAction {
                if viewState.isGestureLocked {
                    viewState.isGestureLocked = false
                    viewState.showControls()
                } else {
                    viewState.toggleControls()
                }
            }
            .accessibilityFocused($isAccessibilityFocused)
            .accessibilitySortPriority(-1)
            .onChange(of: isAccessibilityFocused) {
                viewState.isAccessibilityFocusOnVideo = isAccessibilityFocused
                announcedSeconds = mediaSession.seconds
            }
            .onDisappear {
                viewState.isAccessibilityFocusOnVideo = false
            }
            .onChange(of: isPresentingOverlay) {
                UIAccessibility.post(notification: .layoutChanged, argument: nil)

                guard !isPresentingOverlay, UIAccessibility.isVoiceOverRunning else { return }

                isAccessibilityFocused = true
            }
            .background {
                // Couchfin: read the live position in a small child, and only for VoiceOver. Reading it
                // here rebuilt this view, and the video surface inside it, on every video frame.
                if isVoiceOverRunning {
                    AnnouncedPositionTracker(
                        announcedSeconds: $announcedSeconds,
                        isPaused: isAccessibilityFocused
                    )
                }
            }
            #endif
        }
    }

    #if os(iOS)
    /// Couchfin: keeps the video's spoken position current, once a second.
    struct AnnouncedPositionTracker: View {

        @Environment(MediaSession.self)
        private var mediaSession

        @Binding
        var announcedSeconds: Duration

        /// While VoiceOver focus is on the video, the value holds still so it is not re-read mid-sentence.
        let isPaused: Bool

        @ContentBuilder
        var body: some View {
            Color.clear
                .accessibilityHidden(true)
                .onChange(of: mediaSession.seconds.components.seconds, initial: true) {
                    guard !isPaused else { return }

                    announcedSeconds = mediaSession.seconds
                }
        }
    }
    #endif

    struct PlaybackControlsContainerView: View {

        @Environment(ViewState.self)
        private var viewState

        let playbackControls: AnyView

        private var panGestureDirection: Direction {
            if viewState.canPanZoom {
                .all
            } else {
                if viewState.isPresentingSupplement {
                    .vertical
                } else {
                    if viewState.isPresentingControls {
                        if viewState.supplements.isEmpty {
                            []
                        } else {
                            Direction.up
                        }
                    } else {
                        .allButDown
                    }
                }
            }
        }

        @ContentBuilder
        var body: some View {
            Group {
                #if os(iOS)
                SafeRegion(systemInsets: .none) {
                    SafeRegionItem {
                        GestureView()
                            .environment(\.panGestureDirection, panGestureDirection)
                    }
                    .ignoresSafeRegion(.all)

                    SafeRegionItem { playbackControls }
                        .ignoresSafeRegion(.all)
                }
                #else
                playbackControls
                    .modifier(OverlayToastModifier(proxy: viewState.toastProxy))
                #endif
            }
            #if os(iOS)
            .environment(
                    \.longPressAction,
                    .init(
                        action: {
                            viewState.containerView?.handleLongPressGesture(
                                location: $0,
                                unitPoint: $1,
                                state: $2
                            )
                        }
                    )
                )
                .environment(
                    \.panAction,
                    .init(
                        action: {
                            viewState.containerView?.handlePanGesture(
                                translation: $0,
                                velocity: $1,
                                location: $2,
                                unitPoint: $3,
                                state: $4
                            )
                        }
                    )
                )
                .environment(
                    \.pinchAction,
                    .init(
                        action: {
                            viewState.containerView?.handlePinchGesture(
                                scale: $0,
                                location: $1,
                                state: $2
                            )
                        }
                    )
                )
                .environment(
                    \.tapGestureAction,
                    .init(
                        action: {
                            viewState.containerView?.handleTapGesture(
                                location: $0,
                                unitPoint: $1,
                                count: $2
                            )
                        }
                    )
                )
            #endif
        }
    }
}
