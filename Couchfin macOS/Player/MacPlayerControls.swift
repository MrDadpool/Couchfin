//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

/// Shared playback actions with pointer controls and native Mac window actions.
struct MacPlayerControls: View {

    @Environment(MediaSession.self)
    private var mediaSession

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    @Default(.VideoPlayer.jumpBackwardInterval)
    private var jumpBackwardInterval
    @Default(.VideoPlayer.jumpForwardInterval)
    private var jumpForwardInterval

    let isFullScreen: Bool
    let toggleFullScreen: () -> Void
    let close: () -> Void
    let controlsHoverChanged: (Bool) -> Void

    @ContentBuilder
    var body: some View {
        VStack(spacing: 0) {
            topBar.onHover(perform: controlsHoverChanged)
            Spacer(minLength: 0)
            bottomBar.onHover(perform: controlsHoverChanged)
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    @ContentBuilder
    private var topBar: some View {
        HStack(spacing: 12) {
            Text(mediaSession.item.displayTitle)
                .font(.title3.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 12)

            MacPlayerVolume()

            PlayerIconButton(L10n.close, systemImage: "xmark", action: close)
        }
        .padding(.horizontal, 20)
        .padding(.top, isFullScreen ? 20 : 36)
        .padding(.bottom, 32)
        .background {
            LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }

    @ContentBuilder
    private var bottomBar: some View {
        VStack(spacing: 10) {
            MacPlayerTimeline()

            HStack(spacing: 18) {
                transport

                Spacer(minLength: 12)

                MacPlayerOptions()

                PlayerIconButton(
                    isFullScreen ? L10n.exitFullScreen : L10n.enterFullScreen,
                    systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    action: toggleFullScreen
                )
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 18)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }

    @ContentBuilder
    private var transport: some View {
        let queue = mediaSession.queue

        HStack(spacing: 18) {
            if let queue {
                PlayerIconButton(L10n.playPreviousItem, systemImage: "backward.end.fill") {
                    if let previous = queue.previousItem {
                        mediaSession.playNewItem(intent: previous)
                    }
                }
                .disabled(queue.previousItem == nil)
            }

            PlayerIconButton(L10n.jumpBackward, systemImage: jumpBackwardInterval.secondarySystemImage) {
                mediaSession.seek(by: .zero - jumpBackwardInterval.rawValue)
            }
            .disabled(!mediaSession.canSeek)

            PlayerIconButton(
                mediaSession.playbackRequestStatus == .playing ? L10n.pause : L10n.play,
                systemImage: mediaSession.playbackRequestStatus == .playing ? "pause.fill" : "play.fill",
                size: 30
            ) {
                mediaSession.togglePlayPause()
            }
            .disabled(!mediaSession.canControlPlayback)

            PlayerIconButton(L10n.jumpForward, systemImage: jumpForwardInterval.systemImage) {
                mediaSession.seek(by: jumpForwardInterval.rawValue)
            }
            .disabled(!mediaSession.canSeek)

            if let queue {
                PlayerIconButton(L10n.playNextItem, systemImage: "forward.end.fill") {
                    if let next = queue.nextItem {
                        mediaSession.playNewItem(intent: next)
                    }
                }
                .disabled(queue.nextItem == nil)
            }
        }
    }
}

// MARK: - Timeline

private struct MacPlayerTimeline: View {

    @Environment(MediaSession.self)
    private var mediaSession

    /// The position under the mouse while dragging; nil when not scrubbing.
    @State
    private var scrubSeconds: Double?

    private var durationSeconds: Double {
        let seconds = mediaSession.duration?.seconds ?? 0
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    private var positionSeconds: Double {
        let seconds = scrubSeconds ?? mediaSession.seconds.seconds
        return seconds.isFinite ? min(max(seconds, 0), durationSeconds) : 0
    }

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            Text(Self.format(positionSeconds))
                .frame(minWidth: 56, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { positionSeconds },
                    set: { scrubSeconds = $0 }
                ),
                in: 0 ... max(durationSeconds, 1)
            ) { isEditing in
                guard !isEditing, let scrubSeconds else { return }

                mediaSession.seek(to: .seconds(scrubSeconds))
                self.scrubSeconds = nil
            }
            .accessibilityLabel(L10n.playbackPosition)
            .controlSize(.small)
            .tint(.white)
            .disabled(!mediaSession.canSeek || durationSeconds <= 0)

            Text(verbatim: "-" + Self.format(max(durationSeconds - positionSeconds, 0)))
                .frame(minWidth: 56, alignment: .leading)
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.white.opacity(0.9))
    }

    private static func format(_ seconds: Double) -> String {
        let duration = Duration.seconds(seconds.rounded(.down))
        return seconds >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}

// MARK: - Button

private struct PlayerIconButton: View {

    let title: String
    let systemImage: String
    let size: CGFloat
    let action: () -> Void

    init(_ title: String, systemImage: String, size: CGFloat = 17, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.action = action
    }

    @Environment(\.isEnabled)
    private var isEnabled

    @ContentBuilder
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .semibold))
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(.rect)
        }
        .opacity(isEnabled ? 1 : 0.4)
        .help(title)
        .accessibilityLabel(title)
    }
}
