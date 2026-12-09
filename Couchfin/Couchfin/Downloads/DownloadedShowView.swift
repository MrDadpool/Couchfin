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

// MARK: - Grouping

/// Couchfin: a show's finished episode downloads, grouped for On This Device.
struct DownloadedShow: Identifiable {

    let seriesID: String
    let name: String
    /// Newest first.
    let records: [DownloadRecord]

    var id: String {
        seriesID
    }

    var totalBytes: Int64 {
        records.reduce(0) { $0 + ($1.bytesExpected ?? $1.bytesReceived) }
    }

    /// Seasons in order, episodes in order within each.
    var seasons: [(number: Int?, records: [DownloadRecord])] {
        Dictionary(grouping: records, by: \.seasonNumber)
            .map { (number: $0.key, records: $0.value.sorted { ($0.episodeNumber ?? .max) < ($1.episodeNumber ?? .max) }) }
            .sorted { ($0.number ?? .max) < ($1.number ?? .max) }
    }
}

/// One line of the finished part of the Downloads section: a single download, or a show with its episodes.
enum FinishedDownloadEntry: Identifiable {

    case record(DownloadRecord)
    case show(DownloadedShow)

    var id: String {
        switch self {
        case let .record(record): record.id.itemID
        case let .show(show): "show-\(show.seriesID)"
        }
    }
}

extension DownloadManager {

    /// Finished downloads of the signed-in user, newest first: episodes grouped by show, everything else on its own.
    var finishedEntries: [FinishedDownloadEntry] {
        let finished = records(for: currentOwner)
            .filter(\.isPlayable)
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }

        var entries: [FinishedDownloadEntry] = []
        var showIndexes: [String: Int] = [:]
        var showRecords: [String: [DownloadRecord]] = [:]

        for record in finished {
            guard let seriesID = record.seriesID else {
                entries.append(.record(record))
                continue
            }

            if showIndexes[seriesID] == nil {
                showIndexes[seriesID] = entries.count
                // Placeholder, filled in below once every episode is collected.
                entries.append(.show(DownloadedShow(seriesID: seriesID, name: "", records: [])))
            }
            showRecords[seriesID, default: []].append(record)
        }

        for (seriesID, index) in showIndexes {
            let records = showRecords[seriesID] ?? []
            entries[index] = .show(DownloadedShow(
                seriesID: seriesID,
                name: records.first?.seriesName ?? records.first?.title ?? "",
                records: records
            ))
        }

        return entries
    }

    func downloadedShow(seriesID: String) -> DownloadedShow? {
        for entry in finishedEntries {
            if case let .show(show) = entry, show.seriesID == seriesID {
                return show
            }
        }
        return nil
    }

    func artworkURL(for record: DownloadRecord, preferring names: [String]) -> URL? {
        for name in names {
            if let path = record.artworkRelativePaths[name],
               let url = contained(fileURL(for: record, relativePath: path), in: record) {
                return url
            }
        }
        return nil
    }
}

extension NavigationRoute {

    static func downloadedShow(seriesID: String) -> NavigationRoute {
        NavigationRoute(id: "downloadedShow-\(seriesID)") {
            DownloadedShowView(seriesID: seriesID)
        }
    }
}

// MARK: - Show row

/// A show in the Downloads section: artwork, name, episode count and size. Opens the show's episodes.
struct DownloadedShowRow: View {

    let show: DownloadedShow
    @ObservedObject
    var manager: DownloadManager

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            DownloadArtwork(url: show.records.first.flatMap { manager.artworkURL(for: $0, preferring: ["series", "primary"]) })

            VStack(alignment: .leading, spacing: 4) {
                Text(show.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)

                Text([L10n.episodeCount(show.records.count), show.totalBytes.formatted(.byteCount(style: .file))]
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Download artwork, or a film symbol when there is none.
struct DownloadArtwork: View {

    let url: URL?

    @ContentBuilder
    var body: some View {
        Group {
            if let url, let image = DownloadArtworkCache.image(at: url) {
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

// MARK: - Storage

/// How much space downloads use, and what is left on the device.
struct DownloadStorageRow: View {

    @ObservedObject
    var manager: DownloadManager

    /// Media files on disk; subtitles and artwork are a few KB each.
    private var usedBytes: Int64 {
        manager.records(for: manager.currentOwner).reduce(0) { $0 + $1.bytesReceived }
    }

    private var freeBytes: Int64? {
        let free = manager.conditions.freeBytes
        return free == .max ? nil : free
    }

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                freeBytes.map {
                    L10n.downloadsStorageUsedFree(
                        usedBytes.formatted(.byteCount(style: .file)),
                        $0.formatted(.byteCount(style: .file))
                    )
                } ?? L10n.downloadsStorageUsed(usedBytes.formatted(.byteCount(style: .file))),
                systemImage: "internaldrive"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if let freeBytes, usedBytes + freeBytes > 0 {
                ProgressView(value: Double(usedBytes), total: Double(usedBytes + freeBytes))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Show screen

/// A downloaded show's episodes by season. Tap to play; delete one, a season or the whole show.
struct DownloadedShowView: View {

    let seriesID: String

    @ObservedObject
    private var manager = Container.shared.downloadManager()

    @Router
    private var router

    @PlayMedia
    private var playMedia

    @State
    private var recordToDelete: DownloadRecord?
    @State
    private var seasonToDelete: Int??
    @State
    private var isDeletingShow = false

    private var show: DownloadedShow? {
        manager.downloadedShow(seriesID: seriesID)
    }

    private func seasonTitle(_ number: Int?) -> String {
        number.map { L10n.posterAccessibilitySeason($0) } ?? L10n.season
    }

    @ContentBuilder
    var body: some View {
        List {
            if let show {
                ForEach(show.seasons, id: \.number) { season in
                    Section {
                        ForEach(season.records) { record in
                            Button {
                                play(record)
                            } label: {
                                DownloadRow(record: record, manager: manager)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(AppTheme.cinemaBackground)
                            .swipeActions(edge: .trailing) {
                                Button(L10n.delete, systemImage: "trash", role: .destructive) {
                                    recordToDelete = record
                                }
                            }
                            .contextMenu {
                                Button(L10n.play, systemImage: "play.fill") {
                                    play(record)
                                }
                                Button(L10n.deleteDownload, systemImage: "trash", role: .destructive) {
                                    recordToDelete = record
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(seasonTitle(season.number))
                            Spacer()
                            if show.seasons.count > 1 {
                                Button(L10n.deleteSeasonDownloads, role: .destructive) {
                                    seasonToDelete = .some(season.number)
                                }
                                .font(.subheadline)
                                .textCase(nil)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.cinemaBackground)
        .navigationTitle(show?.name ?? "")
        .toolbar {
            if show != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.deleteShowDownloads, systemImage: "trash", role: .destructive) {
                        isDeletingShow = true
                    }
                }
            }
        }
        .onChange(of: show == nil) { _, isGone in
            if isGone {
                router.dismiss()
            }
        }
        .confirmationDialog(
            L10n.deleteDownload,
            isPresented: Binding(get: { recordToDelete != nil }, set: {
                if !$0 {
                    recordToDelete = nil
                }
            }),
            titleVisibility: .visible,
            presenting: recordToDelete
        ) { record in
            Button(L10n.deleteDownload, role: .destructive) {
                manager.delete(record.id)
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: { record in
            Text(record.title)
        }
        .confirmationDialog(
            L10n.deleteSeasonDownloads,
            isPresented: Binding(get: { seasonToDelete != nil }, set: {
                if !$0 {
                    seasonToDelete = nil
                }
            }),
            titleVisibility: .visible,
            presenting: seasonToDelete
        ) { number in
            Button(L10n.deleteSeasonDownloads, role: .destructive) {
                for record in show?.seasons.first(where: { $0.number == number })?.records ?? [] {
                    manager.delete(record.id)
                }
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: { number in
            Text(seasonTitle(number))
        }
        .confirmationDialog(
            L10n.deleteShowDownloads,
            isPresented: $isDeletingShow,
            titleVisibility: .visible
        ) {
            Button(L10n.deleteShowDownloads, role: .destructive) {
                for record in show?.records ?? [] {
                    manager.delete(record.id)
                }
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(show?.name ?? "")
        }
    }

    private func play(_ record: DownloadRecord) {
        guard let intent = DownloadPlayback.intent(for: record) else { return }

        playMedia(intent: intent)
    }
}
