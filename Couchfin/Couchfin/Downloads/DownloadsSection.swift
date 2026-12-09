//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import FactoryKit
import SwiftUI

extension DownloadManager {

    /// Downloads still to finish (queued or running) for the signed-in user; drives the tab badge.
    var activeCount: Int {
        records(for: currentOwner).count { $0.isActive }
    }

    /// The signed-in user's downloads: unfinished ones first (in queue order), then finished, newest first.
    var currentRecords: [DownloadRecord] {
        let records = records(for: currentOwner)
        let unfinished = records.filter { !$0.isPlayable }
        let finished = records
            .filter(\.isPlayable)
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return unfinished + finished
    }
}

/// Couchfin: the Downloads section at the top of On This Device. Every download with its progress,
/// size and status; pause, resume and delete from the row's button, swipe or context menu.
struct DownloadsSection: View {

    @ObservedObject
    private var manager = Container.shared.downloadManager()

    @State
    private var recordToDelete: DownloadRecord?
    @State
    private var showToDelete: DownloadedShow?
    @State
    private var isDeletingAll = false

    @PlayMedia
    private var playMedia

    @Router
    private var router

    private var records: [DownloadRecord] {
        manager.currentRecords
    }

    private var summary: String? {
        let running = records.count {
            if case .downloading = $0.state {
                true
            } else {
                false
            }
        }
        let waiting = records.count {
            if case .queued = $0.state {
                true
            } else {
                false
            }
        }

        var parts: [String] = []
        if running > 0 {
            parts.append(L10n.downloadsRunningCount(running))
        }
        if waiting > 0 {
            parts.append(L10n.downloadsQueuedCount(waiting))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ContentBuilder
    var body: some View {
        if records.isNotEmpty {
            Section {
                DownloadStorageRow(manager: manager)
                    .listRowBackground(AppTheme.cinemaBackground)

                ForEach(records.filter { !$0.isPlayable }) { record in
                    recordRow(record)
                }

                // Finished: shows grouped, each opening its episodes by season.
                ForEach(manager.finishedEntries) { entry in
                    switch entry {
                    case let .record(record):
                        recordRow(record)
                    case let .show(show):
                        showRow(show)
                    }
                }

                Button(L10n.deleteAllDownloads, systemImage: "trash", role: .destructive) {
                    isDeletingAll = true
                }
                .listRowBackground(AppTheme.cinemaBackground)
            } header: {
                HStack {
                    Text(L10n.downloads)
                    Spacer()
                    if let summary {
                        Text(summary)
                            .textCase(nil)
                    }
                }
            } footer: {
                if let reason = manager.blockingReason, records.contains(where: { !$0.isPlayable }) {
                    Text(Self.blockingDescription(reason))
                }
            }
            .confirmationDialog(
                recordToDelete.map { $0.isPlayable ? L10n.deleteDownload : L10n.cancelDownload } ?? "",
                isPresented: Binding(get: { recordToDelete != nil }, set: {
                    if !$0 {
                        recordToDelete = nil
                    }
                }),
                titleVisibility: .visible,
                presenting: recordToDelete
            ) { record in
                Button(record.isPlayable ? L10n.deleteDownload : L10n.cancelDownload, role: .destructive) {
                    manager.delete(record.id)
                }
                Button(L10n.cancel, role: .cancel) {}
            } message: { record in
                Text(record.title)
            }
            .confirmationDialog(
                L10n.deleteShowDownloads,
                isPresented: Binding(get: { showToDelete != nil }, set: {
                    if !$0 {
                        showToDelete = nil
                    }
                }),
                titleVisibility: .visible,
                presenting: showToDelete
            ) { show in
                Button(L10n.deleteShowDownloads, role: .destructive) {
                    for record in show.records {
                        manager.delete(record.id)
                    }
                }
                Button(L10n.cancel, role: .cancel) {}
            } message: { show in
                Text(show.name)
            }
            .confirmationDialog(
                L10n.deleteAllDownloads,
                isPresented: $isDeletingAll,
                titleVisibility: .visible
            ) {
                Button(L10n.deleteAllDownloads, role: .destructive) {
                    if let owner = manager.currentOwner {
                        manager.deleteAll(for: owner)
                    }
                }
                Button(L10n.cancel, role: .cancel) {}
            } message: {
                Text(L10n.deleteAllDownloadsDescription)
            }
        }
    }

    @ContentBuilder
    private func recordRow(_ record: DownloadRecord) -> some View {
        row(for: record)
            .listRowBackground(AppTheme.cinemaBackground)
            .swipeActions(edge: .trailing) {
                Button(L10n.delete, systemImage: "trash", role: .destructive) {
                    recordToDelete = record
                }
            }
            .contextMenu {
                actions(for: record)
            }
    }

    @ContentBuilder
    private func showRow(_ show: DownloadedShow) -> some View {
        Button {
            router.route(to: .downloadedShow(seriesID: show.seriesID))
        } label: {
            DownloadedShowRow(show: show, manager: manager)
        }
        .buttonStyle(.plain)
        .listRowBackground(AppTheme.cinemaBackground)
        .swipeActions(edge: .trailing) {
            Button(L10n.delete, systemImage: "trash", role: .destructive) {
                showToDelete = show
            }
        }
        .contextMenu {
            Button(L10n.deleteShowDownloads, systemImage: "trash", role: .destructive) {
                showToDelete = show
            }
        }
    }

    /// A finished download plays from this device when tapped.
    @ContentBuilder
    private func row(for record: DownloadRecord) -> some View {
        if record.isPlayable {
            Button {
                play(record)
            } label: {
                DownloadRow(record: record, manager: manager)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            DownloadRow(record: record, manager: manager)
        }
    }

    private func play(_ record: DownloadRecord) {
        guard let intent = DownloadPlayback.intent(for: record) else { return }

        playMedia(intent: intent)
    }

    @ContentBuilder
    private func actions(for record: DownloadRecord) -> some View {
        if record.isPlayable {
            Button(L10n.play, systemImage: "play.fill") {
                play(record)
            }
        }

        if record.isActive {
            Button(L10n.pause, systemImage: "pause") {
                manager.pause(record.id)
            }
        } else if record.state.isPaused || record.state.isFailed {
            Button(record.state.isFailed ? L10n.retry : L10n.resume, systemImage: "arrow.down.circle") {
                manager.resume(record.id)
            }
        }

        Button(record.isPlayable ? L10n.deleteDownload : L10n.cancelDownload, systemImage: "trash", role: .destructive) {
            recordToDelete = record
        }
    }

    static func blockingDescription(_ reason: DownloadPauseReason) -> String {
        switch reason {
        case .waitingForWiFi: L10n.downloadsBlockedWiFi
        case .lowStorage: L10n.downloadsBlockedStorage
        case .offline: L10n.downloadsBlockedOffline
        case .user: L10n.downloadPaused
        }
    }
}

/// One download: artwork, title, progress bar, size and status, and a pause or resume button.
struct DownloadRow: View {

    let record: DownloadRecord
    @ObservedObject
    var manager: DownloadManager

    private var subtitle: String? {
        guard let seriesName = record.seriesName else { return nil }

        if let season = record.seasonNumber, let episode = record.episodeNumber {
            return L10n.downloadEpisodeLabel(seriesName, season, episode)
        }
        return seriesName
    }

    private var artworkURL: URL? {
        let path = record.artworkRelativePaths["primary"] ?? record.artworkRelativePaths["series"]
        return path.flatMap { manager.contained(manager.fileURL(for: record, relativePath: $0), in: record) }
    }

    private var sizeText: String {
        let received = record.bytesReceived.formatted(.byteCount(style: .file))

        if record.isPlayable {
            return (record.bytesExpected ?? record.bytesReceived).formatted(.byteCount(style: .file))
        }

        guard let expected = record.bytesExpected else { return received }

        return L10n.downloadBytesOfTotal(received, expected.formatted(.byteCount(style: .file)))
    }

    private var detailText: String {
        ["", sizeText, record.quality.displayTitle].joined(separator: " · ").trimmingCharacters(in: .whitespaces)
    }

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            artwork

            VStack(alignment: .leading, spacing: 4) {
                Text(record.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)

                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if !record.isPlayable {
                    ProgressView(value: record.fractionCompleted ?? 0)
                        .tint(record.isActive ? Color.accentColor : .secondary)
                }

                HStack(spacing: 6) {
                    Label(record.statusTitle, systemImage: record.statusSystemImage)
                        .labelStyle(.titleAndIcon)
                    Text(detailText)
                }
                .font(.caption)
                .foregroundStyle(record.state.isFailed ? .red : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            control
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ContentBuilder
    private var control: some View {
        if record.isActive {
            Button(L10n.pause, systemImage: "pause.circle.fill") {
                manager.pause(record.id)
            }
            .labelStyle(.iconOnly)
            .font(.title)
            .buttonStyle(.borderless)
        } else if record.state.isPaused || record.state.isFailed {
            Button(record.state.isFailed ? L10n.retry : L10n.resume, systemImage: "arrow.down.circle.fill") {
                manager.resume(record.id)
            }
            .labelStyle(.iconOnly)
            .font(.title)
            .buttonStyle(.borderless)
        }
    }

    @ContentBuilder
    private var artwork: some View {
        Group {
            if let artworkURL, let image = DownloadArtworkCache.image(at: artworkURL) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "film")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: 48, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

/// Decoded download artwork, so progress redraws do not decode the JPEG again.
@MainActor
enum DownloadArtworkCache {

    private static let cache = NSCache<NSURL, UIImage>()

    static func image(at url: URL) -> UIImage? {
        if let image = cache.object(forKey: url as NSURL) {
            return image
        }

        guard let image = UIImage(contentsOfFile: url.path) else { return nil }

        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
