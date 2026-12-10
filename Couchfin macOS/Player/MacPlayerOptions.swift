//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

/// Namespace adapters let macOS use the same actions as the iOS toolbar.
extension VideoPlayer {

    enum PlaybackControls {

        enum Toolbar {

            enum ActionButtons {

                typealias ViewState = VideoPlayer.ViewState
            }
        }
    }
}

struct MacPlayerOptions: View {

    private typealias Actions = VideoPlayer.PlaybackControls.Toolbar.ActionButtons

    @Environment(MediaSession.self)
    private var mediaSession
    @Environment(VideoPlayer.ViewState.self)
    private var viewState
    @Default(.VideoPlayer.jumpBackwardInterval)
    private var backwardInterval
    @Default(.VideoPlayer.jumpForwardInterval)
    private var forwardInterval

    @ContentBuilder
    var body: some View {
        Menu {
            Section {
                Actions.Audio()
                Actions.Subtitles()
                if mediaSession.player is MediaPlayerOffsetProviding {
                    Actions.AudioOffset()
                    Actions.SubtitleOffset()
                }
            }
            Section {
                if !mediaSession.item.isLiveStream {
                    Actions.PlaybackRateMenu()
                    if !mediaSession.item.isCouchfinLocalFile,
                       Actions.PlaybackSettings.isAvailable(for: mediaSession.playbackItem) {
                        Actions.PlaybackSettings()
                    }
                }
                Actions.AspectFill()
                if let player = mediaSession.player as? any MediaPlayerPictureInPictureProviding {
                    Actions.PictureInPicture()
                        .disabled((!player.isPiPAvailable && !player.isPiPActive) || player.isPiPTransitioning)
                }
                Actions.SleepTimerMenu()
                if mediaSession.queue != nil {
                    Actions.AutoPlay()
                }
            }
            Section {
                Actions.PreviousChapter()
                    .disabled(!mediaSession.canSeek)
                Actions.NextChapter()
                    .disabled(!mediaSession.canSeek)
                if let item = mediaSession.playbackItem {
                    if mediaSession.item.isCouchfinLocalFile {
                        Button(L10n.session, systemImage: "waveform.circle.fill") {
                            viewState.presentGuestSupplement(MacLocalPlaybackInfo())
                        }
                    }
                    ForEach(VideoPlayerSupplementType.allCases) { kind in
                        if let supplement = kind.makeSupplement(for: item, queue: mediaSession.queue),
                           !mediaSession.item.isCouchfinLocalFile || kind == .chapters ||
                           (kind == .queue && mediaSession.queue?.items.isEmpty == false) {
                            Button(kind.displayTitle, systemImage: kind.systemImage) {
                                viewState.presentGuestSupplement(supplement)
                            }
                        }
                    }
                }
            }
            Section {
                Picker(L10n.jumpBackward, selection: $backwardInterval) {
                    ForEach(MediaJumpInterval.allCases, id: \.self) { interval in
                        Text(interval.displayTitle).tag(interval)
                    }
                }
                Picker(L10n.jumpForward, selection: $forwardInterval) {
                    ForEach(MediaJumpInterval.allCases, id: \.self) { interval in
                        Text(interval.displayTitle).tag(interval)
                    }
                }
            }
        } label: {
            Label(L10n.menu, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(minWidth: 28, minHeight: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.menu)
        .withViewContext(.isInMenu)
        .disabled(!mediaSession.canControlPlayback)
    }
}

struct MacPlayerVolume: View {

    @Environment(MediaSession.self)
    private var mediaSession

    private var volume: Binding<Double>? {
        if let player = mediaSession.player as? MPVMediaPlayer {
            return Binding(get: { player.player.volume / 100 }, set: { player.player.setVolume($0 * 100) })
        }
        if let player = mediaSession.player as? AVMediaPlayer {
            return Binding(get: { Double(player.player.volume) }, set: { player.player.volume = Float($0) })
        }
        return nil
    }

    private var muted: Binding<Bool>? {
        if let player = mediaSession.player as? MPVMediaPlayer {
            return Binding(get: { player.player.isMuted }, set: { player.player.setMuted($0) })
        }
        if let player = mediaSession.player as? AVMediaPlayer {
            return Binding(get: { player.player.isMuted }, set: { player.player.isMuted = $0 })
        }
        return nil
    }

    @ContentBuilder
    var body: some View {
        // AVPlayer publishes volume through KVO, not Observation; refresh its native values.
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            if let volume, let muted {
                HStack {
                    Toggle(isOn: muted) {
                        Label(L10n.mute, systemImage: muted.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .labelStyle(.iconOnly)
                    }
                    .toggleStyle(.button)
                    Slider(value: volume, in: 0 ... 1) {
                        Text(L10n.volume)
                    }
                    .controlSize(.small)
                }
                .frame(width: 120)
            }
        }
    }
}

struct MacPlayerSupplement: View {

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    @ContentBuilder
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(viewState.selectedSupplement?.displayTitle ?? "")
                    .font(.headline)
                Spacer()
                Button(L10n.close, systemImage: "xmark") {
                    viewState.selectedSupplementID = nil
                }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.cancelAction)
            }
            .padding()
            if let supplement = viewState.selectedSupplement {
                AnyView(supplement)
                    .id(supplement.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 420, idealWidth: 700, minHeight: 280, idealHeight: 450)
    }
}

private struct MacLocalPlaybackInfo: VideoPlayerSupplement {

    let id = "MacLocalPlaybackInfo"
    let displayTitle = L10n.session
    @Environment(MediaSession.self)
    private var mediaSession

    @ContentBuilder
    var body: some View {
        Form {
            LabeledContent(L10n.videoPlayer, value: mediaSession.player?.displayTitle ?? L10n.unknown)
            LabeledContent(L10n.playbackSpeed, value: mediaSession.effectiveRate.formatted(.playbackRate))
            if let item = mediaSession.playbackItem {
                ForEach(item.videoStreams + item.audioStreams, id: \.index) { stream in
                    Text(stream.displayTitle ?? L10n.unknown)
                }
            }
        }
        .padding()
    }
}
