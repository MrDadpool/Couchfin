//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if !os(macOS)
import AVFoundation
#endif
import Combine
import Defaults
import JellyfinAPI
import Logging
import MPVUI
import SwiftUI

@MainActor
@Observable
final class MPVMediaPlayer {

    let displayTitle = MediaPlayerType.mpv.displayTitle
    let playbackProfile = PlaybackProfile.local(.mpv)

    let player = MPVPlayer(configuration: MPVMediaPlayer.configuration(boost: Defaults[.VideoPlayer.volumeBoost]))
    private let textSubtitles = TextSubtitlePresentation()

    @ObservationIgnored
    weak var mediaSession: MediaSession?

    private(set) var videoState = VideoPlaybackState()

    @ObservationIgnored
    private var loadedItem: MediaPlayerItem?
    @ObservationIgnored
    private var loadGeneration: UInt64?

    @ObservationIgnored
    private var eventObservation: AnyCancellable?
    @ObservationIgnored
    private var timingObservation: AnyCancellable?

    @ObservationIgnored
    private var seekTask: Task<Void, Never>?
    private var decoderLogTask: Task<Void, Never>?
    @ObservationIgnored
    private var pendingSeek: PlaybackTimeline.Seek?
    @ObservationIgnored
    private var pendingPlaybackStatus: MediaSession.PlaybackRequestStatus?

    @ObservationIgnored
    private var subtitleLoads: [Int: Task<Bool, Never>] = [:]

    /// Couchfin: start-up timing in the log, so a slow start shows where its time goes.
    @ObservationIgnored
    private let startupLogger = Logger.couchfin()
    @ObservationIgnored
    private var loadStartedAt: ContinuousClock.Instant?
    @ObservationIgnored
    private var loggedStartupEvents: Set<String> = []

    @ObservationIgnored
    private var observedState: MPVPlaybackState = .idle
    @ObservationIgnored
    private var observedPaused = true
    @ObservationIgnored
    private var observedPlayback = PlaybackState()
    @ObservationIgnored
    private var information = MPVMediaInformation.empty

    @ObservationIgnored
    private var appliedAudioOffset: Duration?
    @ObservationIgnored
    private var appliedSubtitleOffsets: [MPVSubtitleRole: Duration] = [:]

    @ObservationIgnored
    private var automaticPiPRequested = false

    /// Couchfin: set when the app leaves the foreground or the system takes the audio session.
    /// See `reloadAudioOutputIfNeeded()`.
    @ObservationIgnored
    private var audioOutputNeedsReload = false
    /// Couchfin: set when the app goes to the background with video not in Picture in Picture.
    @ObservationIgnored
    private var videoDecoderNeedsReset = false
    /// Alternates so each reset is a real change of `hwdec`; both lists try VideoToolbox first.
    @ObservationIgnored
    private var usesAlternateHardwareDecoding = false
    @ObservationIgnored
    private var audioOutputObservations = Set<AnyCancellable>()
    /// Couchfin: a pending audio output rebuild (first start in this process, or after a route change).
    @ObservationIgnored
    private var audioRebuildTask: Task<Void, Never>?
    /// Couchfin: set once this process has rebuilt the audio output after its first start.
    /// See `scheduleFirstStartAudioRebuild()`.
    private static var hasRebuiltAudioAfterFirstStart = false
    #if os(iOS)
    @ObservationIgnored
    private var automaticPiPObservation: AnyCancellable?
    #endif

    init() {
        let logger = Logger.couchfin()

        player.logHandler = { message in
            let level: Logger.Level

            switch message.level {
            case .fatal, .error:
                level = .error

            case .warning:
                level = .warning

            default:
                return
            }

            logger.log(level: level, "mpv [\(message.prefix)]: \(Self.redacted(message.message))")
        }

        #if os(iOS)
        automaticPiPObservation = observeAutomaticPictureInPicture()
        #endif

        observeAudioOutputDisruptions()
    }

    isolated deinit {
        stop()
    }
}

extension MPVMediaPlayer: VideoMediaPlayer {

    func load(_ item: MediaPlayerItem) {
        clearItem()
        loadedItem = item

        // Couchfin: let mpv start on the preferred audio language. The app's own selection still applies after load.
        let audioLanguages = MediaPlaybackPreferences.current.mpvAudioLanguages
        if audioLanguages.isNotEmpty {
            player.setProperty("alang", to: audioLanguages)
        }

        loadStartedAt = .now
        loggedStartupEvents = []
        let resumeSeconds = item.baseItem.isLiveStream ? 0 : Int(item.baseItem.startSeconds?.seconds ?? 0)
        startupLogger.info("Startup: loading \(item.url.isFileURL ? "file" : "stream"), resume at \(resumeSeconds)s")

        player.load(
            item.url,
            playAutomatically: mediaSession?.playbackRequestStatus == .playing,
            startTime: item.baseItem.isLiveStream ? nil : item.baseItem.startSeconds
        )
        loadGeneration = player.generation

        textSubtitles.start(player) { [weak self] in
            self?.loadedItem?.replaySubtitles?.refresh()
        }

        item.setTrackIndexes(.init())
        setRate(mediaSession?.rate ?? 1)
        item.applyPlaybackOffsets()
        observePlayback(of: item)
    }

    func play() {
        guard loadedItem != nil else {
            return
        }

        pendingPlaybackStatus = .playing
        reloadAudioOutputIfNeeded()
        player.play()
    }

    func pause() {
        guard loadedItem != nil else {
            return
        }

        pendingPlaybackStatus = .paused
        player.pause()
    }

    func stop() {
        clearItem()
        player.stop()
    }

    func seek(_ request: PlaybackTimeline.Seek) {
        guard loadedItem != nil, player.isSeekable || player.state == .ended else {
            mediaSession?.playerDidCompleteSeek(request, position: nil, from: self)
            return
        }

        cancelSeek()
        pendingSeek = request
        player.clearLastError()

        let generation = player.generation

        seekTask = Task { [weak self, player] in
            let position: Duration?

            do {
                position = try await player.seekAndWait(to: request.target).position
            } catch is CancellationError {
                return
            } catch {
                position = nil
            }

            guard !Task.isCancelled, let self, loadGeneration == generation, pendingSeek?.id == request.id else {
                return
            }

            pendingSeek = nil
            seekTask = nil
            mediaSession?.playerDidCompleteSeek(request, position: position, from: self)

            if loadGeneration == generation, observedState == .ended, loadedItem?.baseItem.isLiveStream == false {
                mediaSession?.ended(from: self)
            }
        }
    }

    func cancelSeek() {
        pendingSeek = nil
        seekTask?.cancel()
        seekTask = nil
    }

    func setRate(_ rate: Double) {
        player.setPlaybackRate(rate)
    }

    func setStream(_ stream: MediaStream) {
        switch stream.type {
        case .audio:
            // M3U Live TV reports -1 for an unknown index. Preserve mpv's audio selection.
            guard let index = stream.index, index >= 0 else {
                return
            }

            if let track = player.audioTracks.first(where: { $0.mpvID == index }), !track.isSelected {
                player.selectTrack(track.id)
            }

        case .subtitle:
            setSubtitle(stream.index, for: .primary)

        default:
            break
        }
    }

    @ContentBuilder
    func videoPlayerBody(layout: VideoPlayer.VideoLayout) -> some View {
        MPVVideoPlayerView(player: player, textSubtitles: textSubtitles, layout: layout, isPictureInPictureActive: isPiPActive)
    }

    /// Replacing an item keeps MPVUI's native client and renderer available for the next load.
    private func clearItem() {
        eventObservation = nil
        timingObservation = nil

        loadedItem = nil
        loadGeneration = nil

        cancelSeek()

        decoderLogTask?.cancel()
        decoderLogTask = nil

        audioRebuildTask?.cancel()
        audioRebuildTask = nil

        for task in subtitleLoads.values {
            task.cancel()
        }

        subtitleLoads.removeAll()

        pendingPlaybackStatus = nil
        observedState = .idle
        observedPaused = true
        observedPlayback = PlaybackState()
        information = .empty

        appliedAudioOffset = nil
        appliedSubtitleOffsets.removeAll()

        textSubtitles.clear()
        videoState = VideoPlaybackState()
    }

    private func setSubtitle(_ index: Int?, for role: MPVSubtitleRole) {
        guard loadedItem != nil else {
            return
        }

        let track = player.subtitleTracks.first { $0.mpvID == index }

        if player.selectedSubtitle(for: role)?.id != track?.id {
            player.selectSubtitle(track?.id, for: role)
        }
    }

    private func observePlayback(of item: MediaPlayerItem) {
        let events = player.makeEventStream()
        let timing = player.makeTimingStream()

        eventObservation = Task { [weak self, weak item] in
            for await event in events {
                guard !Task.isCancelled, let self, let item, loadedItem === item, event.generation == loadGeneration else {
                    return
                }

                receive(event, for: item)
            }
        }
        .asAnyCancellable()

        timingObservation = Task { [weak self, weak item] in
            for await value in timing {
                guard !Task.isCancelled, let self, let item, loadedItem === item, value.generation == loadGeneration else {
                    return
                }

                updateTiming(
                    position: value.position,
                    duration: value.duration,
                    seekable: value.isSeekable,
                    buffering: value.buffer.isBuffering
                )
            }
        }
        .asAnyCancellable()
    }

    private func receive(_ event: MPVPlaybackEvent, for item: MediaPlayerItem) {
        switch event.change {
        case let .snapshot(snapshot):
            observedState = snapshot.state
            observedPaused = snapshot.isPaused
            observedPlayback.isReady = snapshot.isPlaybackReady

            updateTiming(
                position: snapshot.position,
                duration: snapshot.duration,
                seekable: snapshot.isSeekable,
                buffering: snapshot.buffer.isBuffering
            )

            updateMediaInformation(snapshot.mediaInformation, for: item)
            publishPlaybackState()

        case let .pauseChanged(paused):
            observedPaused = paused
            publishPlaybackState()

        case let .readinessChanged(ready):
            observedPlayback.isReady = ready
            if ready {
                logStartup("ready")
            }
            publishPlaybackState()

            if ready, loadedItem === item {
                updateTracks(for: item)
            }

        case let .stateChanged(state):
            observedState = state
            publishPlaybackState()

            if case .failed = state {} else {
                logStartup("state \(state)")
            }

            guard loadedItem === item else {
                return
            }

            switch state {
            case .ended:
                mediaSession?.playerDidUpdatePosition(player.position, from: self)

                if pendingSeek == nil, !item.baseItem.isLiveStream {
                    mediaSession?.ended(from: self)
                }

            case let .failed(error):
                mediaSession?.logger.error("MPV playback failed: \(Self.redacted(error.message))")
                mediaSession?.playerDidFail(error, from: self)

            case .ready:
                updateTracks(for: item)

            default:
                break
            }

        case let .mediaInformationChanged(value):
            updateMediaInformation(value, for: item)

        case .videoFeaturesChanged:
            updateAutomaticPiP()

        case .audioChanged, .chapterChanged, .error, .seekCompleted, .externalTrackLoaded:
            break
        }
    }

    /// Logs each start-up milestone once per load.
    private func logStartup(_ event: String, detail: String = "") {
        guard let loadStartedAt, loggedStartupEvents.insert(event).inserted else { return }

        let elapsed = loadStartedAt.duration(to: .now).seconds
        startupLogger.info("Startup: \(event)\(detail) after \(String(format: "%.2f", elapsed))s")
    }

    private func updateTiming(position: Duration, duration: Duration, seekable: Bool, buffering: Bool) {
        mediaSession?.playerDidUpdatePosition(position, from: self)

        if buffering {
            logStartup("buffering")
        } else if position > .zero, observedState == .playing {
            logStartup("playing", detail: " at \(Int(position.seconds))s")
            scheduleFirstStartAudioRebuild()
        }

        let previous = observedPlayback

        observedPlayback.duration = duration > .zero ? duration : nil
        observedPlayback.isSeekable = seekable
        observedPlayback.isBuffering = buffering

        if previous != observedPlayback {
            publishPlaybackState()
        }
    }

    private func publishPlaybackState() {
        var state = observedPlayback
        state.isPlaying = observedState == .playing && !observedPaused
        state.isSeeking = observedState == .seeking
        state.isSeekable = state.isSeekable || observedState == .ended

        mediaSession?.playerDidUpdate(state, from: self)

        let observed: MediaSession.PlaybackRequestStatus = observedPaused ? .paused : .playing

        if state.isReady, pendingPlaybackStatus == nil || pendingPlaybackStatus == observed {
            pendingPlaybackStatus = nil
            mediaSession?.playerDidRequestPlayback(observed, from: self)
        }
    }

    private func updateMediaInformation(_ value: MPVMediaInformation, for item: MediaPlayerItem) {
        let tracksChanged = information.tracks != value.tracks
        let decodingChanged = information.videoCodec != value.videoCodec || information.hardwareDecoder != value.hardwareDecoder
        information = value

        // Couchfin: software decoding runs the CPU flat out and heats the phone. Log which one is in use.
        // mpv reports "no" while it is still trying the hardware decoder, so log once the value holds.
        if decodingChanged {
            decoderLogTask?.cancel()
            decoderLogTask = nil

            if let codec = value.videoCodec {
                let decoder = value.hardwareDecoder.flatMap { $0.isEmpty || $0 == "no" ? nil : $0 }
                let message = "Video decoding: \(codec), \(decoder.map { "hardware (\($0))" } ?? "software")"

                decoderLogTask = Task {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }

                    Logger.couchfin().info("\(message)")
                }
            }
        }

        let size = value.presentationDimensions.map { CGSize(width: $0.width, height: $0.height) } ?? .zero

        if videoState.videoSize != size {
            videoState.videoSize = size
        }

        if tracksChanged {
            updateTracks(for: item)
        }

        updateAutomaticPiP()
    }

    private func updateTracks(for item: MediaPlayerItem) {
        guard !information.tracks.isEmpty, player.isPlaybackReady, loadedItem === item else {
            return
        }

        let map = MediaTrackIndexMap.mpv(
            mediaStreams: item.mediaSource.mediaStreams ?? [],
            tracks: information.tracks,
            isTranscoding: item.mediaSource.transcodingURL != nil,
            selectedAudioStreamIndex: item.selectedAudioStreamIndex
        )

        if item.indexMap != map {
            item.setTrackIndexes(map)
        }
    }

    private nonisolated static func redacted(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"(?i)\b(?:https?|rtsp|rtmp|ftp|file)://[^\s]+"#, with: "<URL>", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MPVMediaPlayer: MediaPlayerOffsetProviding {

    func setOffset(_ seconds: Duration, for type: MediaStreamType) {
        switch type {
        case .audio:
            guard appliedAudioOffset != seconds else {
                return
            }

            appliedAudioOffset = seconds
            player.setAudioDelay(seconds)

        case .subtitle:
            setSubtitleOffset(seconds, for: .primary)

        default:
            break
        }
    }

    private func setSubtitleOffset(_ seconds: Duration, for role: MPVSubtitleRole) {
        guard appliedSubtitleOffsets[role] != seconds else {
            return
        }

        appliedSubtitleOffsets[role] = seconds
        player.setSubtitleDelay(seconds, for: role)
    }
}

extension MPVMediaPlayer: MediaPlayerSecondarySubtitleProviding {

    func setSecondarySubtitle(_ index: Int?) {
        setSubtitle(index, for: .secondary)
    }

    func setSecondarySubtitleOffset(_ seconds: Duration) {
        setSubtitleOffset(seconds, for: .secondary)
    }
}

extension MPVMediaPlayer: MediaPlayerExternalSubtitleProviding {

    /// Imports only requested sidecars. A failed import is removed so a later request can retry.
    func prepareSubtitle(_ stream: MediaStream) async -> Bool {
        guard let item = loadedItem,
              let generation = loadGeneration,
              stream.isSidecarSubtitle,
              let index = stream.index,
              index >= 0
        else {
            return false
        }

        if let mapped = item.indexMap.playerIndex(for: index), mapped >= 0 {
            return true
        }

        if let pending = subtitleLoads[index] {
            return await pending.value
        }

        // Couchfin: a network-share video's subtitles come from its own folder on the share.
        let shareMediaURL = item.baseItem.isCouchfinLocalFile && !item.url.isFileURL ? item.url : nil

        guard let url = stream.url(
            with: mediaSession?.userSession?.client,
            localMediaURL: item.url.isFileURL ? item.url : nil,
            shareMediaURL: shareMediaURL
        ) else {
            return false
        }

        let descriptor = MPVExternalTrack(
            url: url,
            type: .subtitle,
            clientID: MPVTrackIdentity.subtitleID(index),
            title: stream.displayTitle,
            language: stream.language,
            selection: .unselected
        )

        let task = Task { [weak self, weak item, player] in
            do {
                _ = try await player.loadExternalTrack(descriptor)

                guard !Task.isCancelled, let self, let item, loadedItem === item, loadGeneration == generation else {
                    return false
                }

                // Mapping applies the latest primary/secondary choices, even if they changed during the read.
                updateMediaInformation(player.mediaInformation, for: item)

                return true
            } catch is CancellationError {
                return false
            } catch {
                guard !Task.isCancelled, let self, loadGeneration == generation else {
                    return false
                }

                let message = (error as? MPVPlayerError)?.message ?? String(describing: error)
                mediaSession?.logger.error("MPV subtitle import failed: \(Self.redacted(message))")

                return false
            }
        }

        subtitleLoads[index] = task

        let loaded = await task.value

        if loadGeneration == generation {
            subtitleLoads[index] = nil
        }

        return loaded
    }
}

extension MPVMediaPlayer: MediaPlayerPictureInPictureProviding {

    var allowsAutomaticPiP: Bool {
        get {
            automaticPiPRequested
        }
        set {
            automaticPiPRequested = newValue
            updateAutomaticPiP()
        }
    }

    private var canCarrySubtitlesInPiP: Bool {
        player.subtitleTracks
            .filter(\.isSelected)
            .allSatisfy { track in
                let capability = track.subtitleCapabilities?.supportsLiveText == true
                    ? player.videoFeatureCapabilities.pictureInPictureSubtitles
                    : player.videoFeatureCapabilities.nativeSubtitles

                return capability.availability == .available
            }
    }

    var isPiPActive: Bool {
        player.pictureInPicture.isActive
    }

    var isPiPAvailable: Bool {
        player.pictureInPicture.isPossible && !player.pictureInPicture.isTransitioning && canCarrySubtitlesInPiP
    }

    var isPiPTransitioning: Bool {
        player.pictureInPicture.isTransitioning
    }

    func startPiP() {
        if isPiPAvailable {
            player.pictureInPicture.start()
        }
    }

    func stopPiP() {
        player.pictureInPicture.stop()
    }

    private func updateAutomaticPiP() {
        let supported = canCarrySubtitlesInPiP
        player.pictureInPicture.allowsAutomaticStartFromInline = automaticPiPRequested && supported

        if !supported, player.pictureInPicture.isActive {
            player.pictureInPicture.stop()
        }
    }
}

extension MPVMediaPlayer: MediaPlayerSubtitleCueProviding {

    var subtitleCues: Set<SubtitleCue> {
        Set(
            (textSubtitles.snapshot?.regions ?? [])
                .filter(\.text.isNotEmpty)
                .map {
                    SubtitleCue(text: $0.text, track: $0.trackID?.mpvID ?? -1, secondary: $0.role == .secondary)
                }
        )
    }

    func canObserveSubtitleCues(at playerIndex: Int) -> Bool {
        player.subtitleTracks.first { $0.mpvID == playerIndex }?.subtitleCapabilities?.supportsLiveText == true
    }
}

// MARK: - Audio output recovery (Couchfin)

extension MPVMediaPlayer {

    /// After the app sits paused in the background (for example, paused and the phone locked), resuming can
    /// leave mpv's Apple audio renderer stuttering every few seconds until the app is relaunched.
    /// Rebuilding the audio output before the next play gives the same clean state as a relaunch.
    private func observeAudioOutputDisruptions() {
        // A new playback after time in the background can open its audio output before iOS finishes
        // reactivating the session; that output stutters like the resume case. Rebuild it once active.
        Notifications[.couchfinAudioSessionDidActivate]
            .publisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, loadedItem != nil else { return }

                audioOutputNeedsReload = false
                player.executeCommand("ao-reload")
                mediaSession?.logger.info("Reloaded audio output after the audio session activated")
            }
            .store(in: &audioOutputObservations)

        Notifications[.applicationDidEnterBackground]
            .publisher
            .sink { [weak self] _ in
                guard let self else { return }

                audioOutputNeedsReload = true
                videoDecoderNeedsReset = !isPiPActive
            }
            .store(in: &audioOutputObservations)

        // iOS tears down the hardware video decoder while the app is in the background. On resume mpv's
        // VideoToolbox decoder fails and falls back to the copy path, which plays 4K HEVC in slow motion
        // for about 30 seconds. Changing `hwdec` makes mpv build a new hardware decoder before playing.
        Notifications[.applicationWillEnterForeground]
            .publisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, videoDecoderNeedsReset else { return }

                videoDecoderNeedsReset = false
                guard loadedItem != nil else { return }

                usesAlternateHardwareDecoding.toggle()
                player.setProperty("hwdec", to: usesAlternateHardwareDecoding ? "videotoolbox,auto-safe" : "auto-safe")
                mediaSession?.logger.info("Reset the hardware video decoder after the background")
            }
            .store(in: &audioOutputObservations)

        #if os(tvOS)
        Notifications[.avAudioSessionInterruption]
            .publisher
            .sink { [weak self] interruption in
                guard interruption.0 == .began else { return }

                self?.audioOutputNeedsReload = true
            }
            .store(in: &audioOutputObservations)
        #elseif os(iOS)
        Notifications[.avAudioSessionDidBecomeInactive]
            .publisher
            .sink { [weak self] source in
                guard source == .system else { return }

                self?.audioOutputNeedsReload = true
            }
            .store(in: &audioOutputObservations)
        #endif

        #if !os(macOS)
        Notifications[.avAudioSessionRouteChange]
            .publisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] reason in
                self?.audioRouteDidChange(reason)
            }
            .store(in: &audioOutputObservations)
        #endif
    }

    /// A cold launch's first playback can stutter every few seconds until the app is relaunched (seen with
    /// AirPods, 2026-12-13): the session, route and Bluetooth link are still settling while mpv opens its
    /// audio output. Rebuilding the output once audio has run for a moment gives the state a relaunch gives.
    /// Only the first start in a process needs it; later starts open their output on a settled route.
    private func scheduleFirstStartAudioRebuild() {
        guard !Self.hasRebuiltAudioAfterFirstStart, audioRebuildTask == nil, let generation = loadGeneration else { return }

        audioRebuildTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }

            audioRebuildTask = nil
            guard loadGeneration == generation, observedState == .playing, !observedPaused else { return }

            Self.hasRebuiltAudioAfterFirstStart = true
            rebuildAudioOutput("after the first start since launch")
        }
    }

    #if !os(macOS)
    /// A new output device (AirPods connecting or switching over from another device) or a changed route
    /// configuration leaves an already open audio output stuttering. Rebuild it on the new route.
    private func audioRouteDidChange(_ reason: AVAudioSession.RouteChangeReason) {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue).joined(separator: ", ")
        mediaSession?.logger.info("Audio route changed (reason \(reason.rawValue)): \(outputs)")

        guard loadedItem != nil else { return }

        switch reason {
        case .newDeviceAvailable, .override, .routeConfigurationChange:
            guard observedState == .playing, !observedPaused else {
                audioOutputNeedsReload = true
                return
            }

            let generation = loadGeneration
            audioRebuildTask?.cancel()
            audioRebuildTask = Task { [weak self] in
                // Bluetooth routes report several changes in a row; rebuild once they stop.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, let self else { return }

                audioRebuildTask = nil
                guard loadGeneration == generation else { return }

                rebuildAudioOutput("after the audio route changed")
            }

        case .oldDeviceUnavailable:
            // Playback pauses (see `NowPlayableObserver`); rebuild on the next play.
            audioOutputNeedsReload = true

        default:
            break
        }
    }
    #endif

    private func rebuildAudioOutput(_ reason: String) {
        audioOutputNeedsReload = false
        player.executeCommand("ao-reload")
        mediaSession?.logger.info("Reloaded audio output \(reason)")
    }

    private func reloadAudioOutputIfNeeded() {
        guard audioOutputNeedsReload else { return }

        rebuildAudioOutput("on play after the background")
    }
}

extension MPVMediaPlayer {

    /// Couchfin: a volume boost needs PCM, so Dolby is decoded by mpv while one is on.
    static func configuration(boost: VolumeBoost) -> MPVPlayerConfiguration {
        MPVPlayerConfiguration(
            additionalOptions: boost.mpvOptions,
            audio: .init(audioSession: .hostManaged, dolbyDecoding: boost == .off ? .automatic : .software)
        )
    }
}
