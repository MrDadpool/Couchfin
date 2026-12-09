//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

extension DownloadQuality {

    var displayTitle: String {
        switch self {
        case .original:
            L10n.original
        case let .transcoded(bitrate):
            transcodedTitle(bitrate: bitrate)
        }
    }

    /// The speed, plus the picture size it roughly gives when it is one of the player's speeds.
    private func transcodedTitle(bitrate: Int) -> String {
        let speed = L10n.bitrateMbps((Double(bitrate) / 1_000_000).formatted(.number.precision(.fractionLength(0 ... 1))))

        guard let resolution = PlaybackBitrate(rawValue: bitrate)?.approximateResolution else { return speed }

        return L10n.bitrateAboutResolution(speed, resolution.displayTitle)
    }

    static var allChoices: [DownloadQuality] {
        [.original] + presets.map { .transcoded(bitrate: $0) }
    }
}

/// Couchfin: the Download sheet for a movie or episode. Picks quality (and the audio track for a
/// converted copy) for a new download, or shows progress with pause, resume and delete for an existing one.
struct DownloadOptionsView: View {

    let item: BaseItemDto
    /// The version to download; the one playback would use.
    let mediaSource: MediaSourceInfo?

    @ObservedObject
    private var manager = Container.shared.downloadManager()

    @Default(.Downloads.lastQuality)
    private var lastQuality

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var quality: DownloadQuality = .original
    @State
    private var audioIndex: Int?
    @State
    private var error: Error?

    private var record: DownloadRecord? {
        item.id.flatMap { manager.record(itemID: $0) }
    }

    private var runtimeSeconds: Double? {
        item.runtime.map { Double($0.components.seconds) }
    }

    private var audioStreams: [MediaStream] {
        (mediaSource?.mediaStreams ?? []).filter { $0.type == .audio && $0.index != nil }
    }

    private func estimatedSize(_ quality: DownloadQuality) -> String? {
        quality.estimatedBytes(runtimeSeconds: runtimeSeconds, originalSize: mediaSource?.size.map(Int64.init))
            .map { $0.formatted(.byteCount(style: .file)) }
    }

    @ContentBuilder
    var body: some View {
        NavigationStack {
            Form {
                if let record, record.state != .removedFromServer || record.mediaRelativePath != nil {
                    statusSection(record)
                } else {
                    qualitySection

                    if case .transcoded = quality, audioStreams.count > 1 {
                        audioSection
                    }

                    spaceSection
                }
            }
            .navigationTitle(item.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.close, systemImage: "xmark") {
                        dismiss()
                    }
                }

                if record == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.download, systemImage: "arrow.down.circle", action: startDownload)
                            .disabled(mediaSource == nil)
                    }
                }
            }
            .errorMessage($error)
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            quality = lastQuality
            if let mediaSource {
                audioIndex = MediaPlaybackPreferences.current.selection(in: mediaSource).audio
            }
        }
    }

    // MARK: New download

    @ContentBuilder
    private var qualitySection: some View {
        Section {
            Picker(L10n.quality, selection: $quality) {
                ForEach(DownloadQuality.allChoices, id: \.self) { choice in
                    LabeledContent(choice.displayTitle) {
                        if let size = estimatedSize(choice) {
                            Text(choice == .original ? size : L10n.downloadAboutSize(size))
                        }
                    }
                    .tag(choice)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(L10n.quality)
        } footer: {
            Text(L10n.downloadQualityDescription)
        }
    }

    @ContentBuilder
    private var audioSection: some View {
        Section(L10n.audio) {
            Picker(L10n.audio, selection: $audioIndex) {
                ForEach(audioStreams, id: \.index) { stream in
                    Text(stream.displayTitle ?? stream.language ?? L10n.unknown)
                        .tag(stream.index)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    @ContentBuilder
    private var spaceSection: some View {
        Section {} footer: {
            VStack(alignment: .leading, spacing: 4) {
                if manager.conditions.freeBytes != .max {
                    Text(L10n.downloadFreeSpace(manager.conditions.freeBytes.formatted(.byteCount(style: .file))))
                }

                if manager.blockingReason == .waitingForWiFi {
                    Text(L10n.downloadWillWaitForWiFi)
                }

                Text(L10n.downloadsWhereToFind)
            }
        }
    }

    private func startDownload() {
        guard let mediaSource else { return }
        guard let userSession = Container.shared.currentUserSession() else {
            error = DownloadManager.DownloadError.notSignedIn
            return
        }

        do {
            let audio: Int? = if case .transcoded = quality {
                audioIndex
            } else {
                nil
            }

            try manager.enqueue(
                item: item,
                mediaSource: mediaSource,
                quality: quality,
                audioStreamIndex: audio,
                userSession: userSession
            )
            lastQuality = quality
            UIDevice.feedback(.success)
            dismiss()
        } catch {
            self.error = error
        }
    }

    // MARK: Existing download

    @ContentBuilder
    private func statusSection(_ record: DownloadRecord) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(record.statusTitle, systemImage: record.statusSystemImage)
                    .font(.headline)

                if record.isActive || record.state.isPaused, let fraction = record.fractionCompleted {
                    ProgressView(value: fraction)
                }

                Text(sizeLine(record))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if case let .failed(message) = record.state {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } footer: {
            if record.state == .removedFromServer {
                Text(L10n.downloadRemovedFromServerDescription)
            }
        }

        Section {
            if record.isActive {
                Button(L10n.pause, systemImage: "pause") {
                    manager.pause(record.id)
                }
            } else if record.state.isPaused || record.state.isFailed {
                Button(record.state.isFailed ? L10n.retry : L10n.resume, systemImage: "arrow.down.circle") {
                    manager.resume(record.id)
                }
            }

            Button(record.isCompleted ? L10n.deleteDownload : L10n.cancelDownload, systemImage: "trash", role: .destructive) {
                manager.delete(record.id)
                dismiss()
            }
        }
    }

    private func sizeLine(_ record: DownloadRecord) -> String {
        let quality = record.quality.displayTitle

        if record.isCompleted {
            return [quality, (record.bytesExpected ?? record.bytesReceived).formatted(.byteCount(style: .file))]
                .joined(separator: " · ")
        }

        let received = record.bytesReceived.formatted(.byteCount(style: .file))
        let total = record.bytesExpected.map { $0.formatted(.byteCount(style: .file)) }
        return [quality, total.map { "\(received) / \($0)" } ?? received].joined(separator: " · ")
    }
}

extension DownloadState {

    var isPaused: Bool {
        if case .paused = self {
            true
        } else {
            false
        }
    }

    var isFailed: Bool {
        if case .failed = self {
            true
        } else {
            false
        }
    }
}

// MARK: - From a poster's menu

/// Couchfin: the download sheet for an item chosen from a poster's or episode card's long-press menu, away from
/// its page. Loads the full item (its versions and tracks) first; a series or season opens the season picker.
struct ItemDownloadSheet: View {

    let item: BaseItemDto

    @State
    private var fullItem: BaseItemDto?
    @State
    private var error: Error?

    @ContentBuilder
    var body: some View {
        if let type = item.type, DownloadAvailability.seasonTypes.contains(type) {
            SeasonDownloadView(item: item)
        } else if let fullItem {
            DownloadOptionsView(item: fullItem, mediaSource: PlaybackIntent(item: fullItem).mediaSource)
        } else {
            NavigationStack {
                Group {
                    if let error {
                        ContentUnavailableView(
                            L10n.downloadFailed,
                            systemImage: "exclamationmark.triangle",
                            description: Text(error.localizedDescription)
                        )
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(item.displayTitle)
                .navigationBarTitleDisplayMode(.inline)
            }
            .task {
                do {
                    guard let session = Container.shared.currentUserSession() else { throw ErrorMessage(L10n.unknownError) }

                    fullItem = try await session.getFullItem(item).snapshot
                } catch {
                    self.error = error
                }
            }
        }
    }
}
