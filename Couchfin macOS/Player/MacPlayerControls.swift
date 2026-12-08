//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

/// Mac player controls: title on top; timeline, transport, audio, subtitles and full screen at the bottom.
struct MacPlayerControls: View {

    @Environment(MediaSession.self)
    private var mediaSession

    let isFullScreen: Bool
    let toggleFullScreen: () -> Void
    let close: () -> Void

    @ContentBuilder
    var body: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            bottomBar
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

                if let playbackItem = mediaSession.playbackItem {
                    AudioMenu(playbackItem: playbackItem)
                    SubtitleMenu(playbackItem: playbackItem)
                }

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

            PlayerIconButton(L10n.skipBackward10, systemImage: "gobackward.10") {
                mediaSession.seek(by: .seconds(-10))
            }
            .disabled(!mediaSession.canSeek)

            PlayerIconButton(
                mediaSession.playbackRequestStatus == .playing ? L10n.pause : L10n.play,
                systemImage: mediaSession.playbackRequestStatus == .playing ? "pause.fill" : "play.fill",
                size: 30
            ) {
                mediaSession.togglePlayPause()
            }
            .keyboardShortcut(.space, modifiers: [])

            PlayerIconButton(L10n.skipForward10, systemImage: "goforward.10") {
                mediaSession.seek(by: .seconds(10))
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
        max(mediaSession.duration?.seconds ?? 0, 0)
    }

    private var positionSeconds: Double {
        min(scrubSeconds ?? mediaSession.seconds.seconds, durationSeconds)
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
                // Keep showing the target until the player reports the new position.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    self.scrubSeconds = nil
                }
            }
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

// MARK: - Audio and subtitles

private struct AudioMenu: View {

    @Bindable
    var playbackItem: MediaPlayerItem

    @ContentBuilder
    var body: some View {
        Menu {
            Picker(L10n.audio, selection: $playbackItem.selectedAudioStreamIndex) {
                ForEach(playbackItem.audioStreams, id: \.index) { stream in
                    Text(stream.displayTitle ?? L10n.unknown)
                        .tag(stream.index as Int?)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 17, weight: .semibold))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.audio)
        .accessibilityLabel(L10n.audio)
        .disabled(playbackItem.audioStreams.count < 2)
    }
}

private struct SubtitleMenu: View {

    let playbackItem: MediaPlayerItem

    private var streams: [MediaStream] {
        playbackItem.subtitleStreams.filter { ($0.index ?? -1) >= 0 }
    }

    private var selection: Binding<Int> {
        Binding(
            get: { playbackItem.subtitleTrackIndex(secondary: false) },
            set: { playbackItem.setSubtitleTrack(index: $0, secondary: false) }
        )
    }

    @ContentBuilder
    var body: some View {
        Menu {
            Picker(L10n.subtitles, selection: selection) {
                Text(L10n.none)
                    .tag(-1)

                ForEach(streams, id: \.index) { stream in
                    Text(stream.displayTitle ?? L10n.unknown)
                        .tag(stream.index ?? -1)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: playbackItem.subtitlesEnabled ? "captions.bubble.fill" : "captions.bubble")
                .font(.system(size: 17, weight: .semibold))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.subtitles)
        .accessibilityLabel(L10n.subtitles)
        .disabled(streams.isEmpty)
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
