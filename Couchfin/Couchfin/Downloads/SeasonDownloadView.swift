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

/// Couchfin: the Download sheet for a series or a season. Pick seasons and a quality; every episode in
/// them is queued (episodes already downloaded are skipped). Converted copies pick each episode's audio
/// track with the same language rule as playback.
struct SeasonDownloadView: View {

    /// A series or a season.
    let item: BaseItemDto

    @ObservedObject
    private var manager = Container.shared.downloadManager()

    @Default(.Downloads.lastQuality)
    private var lastQuality

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var quality: DownloadQuality = .original
    @State
    private var seasons: [BaseItemDto] = []
    /// Couchfin: episodes are picked one by one; a season's row picks or clears all of its episodes.
    @State
    private var selectedEpisodeIDs: Set<String> = []
    @State
    private var expandedSeasons: Set<String> = []
    @State
    private var episodes: [String: [BaseItemDto]] = [:]
    @State
    private var isLoading = true
    @State
    private var error: Error?
    /// This show's auto-download rule; nil until loaded or never set.
    @State
    private var autoRule: AutoDownloadRule?

    @ObservedObject
    private var autoDownloads = AutoDownloadManager.shared

    private var seriesID: String? {
        item.type == .series ? item.id : item.seriesID
    }

    private var selectedEpisodes: [BaseItemDto] {
        seasons
            .flatMap { $0.id.flatMap { episodes[$0] } ?? [] }
            .filter { $0.id.map(selectedEpisodeIDs.contains) == true }
    }

    private func episodeIDs(inSeason seasonID: String) -> Set<String> {
        Set(episodes[seasonID]?.compactMap(\.id) ?? [])
    }

    private var newEpisodes: [BaseItemDto] {
        selectedEpisodes.filter { episode in
            episode.id.flatMap { manager.record(itemID: $0) } == nil
        }
    }

    private func estimatedBytes(_ quality: DownloadQuality) -> Int64? {
        let sizes = newEpisodes.map { episode in
            quality.estimatedBytes(
                runtimeSeconds: episode.runtime.map { Double($0.components.seconds) },
                originalSize: episode.mediaSources?.first?.size.map(Int64.init)
            )
        }

        guard sizes.isNotEmpty, !sizes.contains(nil) else { return nil }

        return sizes.compactMap(\.self).reduce(0, +)
    }

    @ContentBuilder
    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    seasonsSection
                    qualitySection
                    autoDownloadSection
                    summarySection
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

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.download, systemImage: "arrow.down.circle", action: startDownloads)
                        .disabled(newEpisodes.isEmpty)
                }
            }
            .errorMessage($error)
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            quality = lastQuality
        }
        .onChange(of: quality) { _, newQuality in
            // Auto-download uses the sheet's quality.
            guard var rule = autoRule, rule.isEnabled, rule.quality != newQuality else { return }

            rule.quality = newQuality
            saveAutoRule(rule)
        }
        .task {
            await autoDownloads.loadRules()
            if let seriesID {
                autoRule = autoDownloads.rule(seriesID: seriesID)
            }
            await load()
        }
    }

    @ContentBuilder
    private var seasonsSection: some View {
        Section(L10n.seasons) {
            ForEach(seasons, id: \.id) { season in
                let seasonID = season.id ?? ""
                let seasonEpisodeIDs = episodeIDs(inSeason: seasonID)
                let selectedCount = seasonEpisodeIDs.intersection(selectedEpisodeIDs).count
                let isSelected = selectedCount > 0 && selectedCount == seasonEpisodeIDs.count
                let isExpanded = expandedSeasons.contains(seasonID)

                HStack {
                    Button {
                        if isSelected {
                            selectedEpisodeIDs.subtract(seasonEpisodeIDs)
                        } else {
                            selectedEpisodeIDs.formUnion(seasonEpisodeIDs)
                        }
                    } label: {
                        LabeledContent {
                            Image(
                                systemName: isSelected ? "checkmark.circle.fill"
                                    : selectedCount > 0 ? "minus.circle.fill" : "circle"
                            )
                            .foregroundStyle(selectedCount > 0 ? Color.accentColor : .secondary)
                            .accessibilityHidden(true)
                        } label: {
                            Text(season.displayTitle)
                            Text(L10n.episodeCount(episodes[seasonID]?.count ?? 0))
                        }
                    }
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])

                    Button(L10n.episodes, systemImage: isExpanded ? "chevron.up" : "chevron.down") {
                        if isExpanded {
                            expandedSeasons.remove(seasonID)
                        } else {
                            expandedSeasons.insert(seasonID)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 44)
                }

                if isExpanded {
                    ForEach(episodes[seasonID] ?? [], id: \.id) { episode in
                        episodeRow(episode)
                    }
                }
            }
        }
    }

    @ContentBuilder
    private func episodeRow(_ episode: BaseItemDto) -> some View {
        let episodeID = episode.id ?? ""
        let isSelected = selectedEpisodeIDs.contains(episodeID)

        Button {
            if isSelected {
                selectedEpisodeIDs.remove(episodeID)
            } else {
                selectedEpisodeIDs.insert(episodeID)
            }
        } label: {
            LabeledContent {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            } label: {
                Text(episode.displayTitle)
                if let locator = episode.episodeLocator {
                    Text(locator)
                }
            }
        }
        .foregroundStyle(.primary)
        .padding(.leading, 16)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ContentBuilder
    private var qualitySection: some View {
        Section {
            Picker(L10n.quality, selection: $quality) {
                ForEach(DownloadQuality.allChoices, id: \.self) { choice in
                    Text(choice.displayTitle)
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
    private var autoDownloadSection: some View {
        if let seriesID {
            Section {
                Toggle(L10n.autoDownloadKeepNext, isOn: Binding(
                    get: { autoRule?.isEnabled == true },
                    set: { isOn in
                        var rule = autoRule ?? AutoDownloadRule(
                            seriesID: seriesID,
                            seriesName: item.seriesName ?? item.displayTitle,
                            quality: quality
                        )
                        rule.isEnabled = isOn
                        rule.quality = quality
                        saveAutoRule(rule)
                    }
                ))

                if let rule = autoRule, rule.isEnabled {
                    Picker(L10n.autoDownloadEpisodesToKeep, selection: Binding(
                        get: { rule.keepUnwatched },
                        set: { value in
                            var updated = rule
                            updated.keepUnwatched = value
                            saveAutoRule(updated)
                        }
                    )) {
                        ForEach(AutoDownloadRule.keepUnwatchedChoices, id: \.self) { count in
                            Text(count, format: .number)
                                .tag(count)
                        }
                    }

                    Picker(L10n.autoDownloadDeleteWatched, selection: Binding(
                        get: { rule.deleteWatched },
                        set: { value in
                            var updated = rule
                            updated.deleteWatched = value
                            saveAutoRule(updated)
                        }
                    )) {
                        ForEach(WatchedDeletion.allCases, id: \.self) { deletion in
                            Text(deletion.displayTitle)
                                .tag(deletion)
                        }
                    }
                }
            } header: {
                Text(L10n.autoDownload)
            } footer: {
                Text(L10n.autoDownloadDescription)
            }
        }
    }

    private func saveAutoRule(_ rule: AutoDownloadRule) {
        autoRule = rule
        autoDownloads.save(rule)
    }

    @ContentBuilder
    private var summarySection: some View {
        Section {} footer: {
            VStack(alignment: .leading, spacing: 4) {
                if newEpisodes.isNotEmpty {
                    if let bytes = estimatedBytes(quality) {
                        Text(L10n.downloadEpisodesSummary(newEpisodes.count, bytes.formatted(.byteCount(style: .file))))
                    } else {
                        Text(L10n.episodeCount(newEpisodes.count))
                    }
                }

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

    private func load() async {
        defer { isLoading = false }

        guard let userSession = Container.shared.currentUserSession(), let seriesID else {
            error = DownloadManager.DownloadError.notSignedIn
            return
        }

        do {
            if item.type == .season {
                seasons = [item]
            } else {
                var parameters = Paths.GetSeasonsParameters()
                parameters.userID = userSession.user.id
                seasons = try await userSession.client
                    .send(Paths.getSeasons(seriesID: seriesID, parameters: parameters))
                    .value
                    .items ?? []
            }

            for season in seasons {
                guard let seasonID = season.id else { continue }

                var parameters = Paths.GetEpisodesParameters()
                parameters.userID = userSession.user.id
                parameters.seasonID = seasonID
                parameters.fields = [.mediaSources, .mediaStreams]
                parameters.isMissing = false

                episodes[seasonID] = try await userSession.client
                    .send(Paths.getEpisodes(seriesID: seriesID, parameters: parameters))
                    .value
                    .items?
                    .filter { $0.mediaSources?.isNotEmpty == true } ?? []
            }

            if item.type == .season, let id = item.id {
                selectedEpisodeIDs = episodeIDs(inSeason: id)
                expandedSeasons = [id]
            }
        } catch {
            self.error = error
        }
    }

    private func startDownloads() {
        guard let userSession = Container.shared.currentUserSession() else {
            error = DownloadManager.DownloadError.notSignedIn
            return
        }

        let preferences = MediaPlaybackPreferences.current

        do {
            for episode in newEpisodes {
                guard let mediaSource = episode.mediaSources?.first else { continue }

                let audio: Int? = if case .transcoded = quality {
                    preferences.selection(in: mediaSource).audio
                } else {
                    nil
                }

                try manager.enqueue(
                    item: episode,
                    mediaSource: mediaSource,
                    quality: quality,
                    audioStreamIndex: audio,
                    userSession: userSession
                )
            }

            lastQuality = quality
            UIDevice.feedback(.success)
            dismiss()
        } catch {
            self.error = error
        }
    }
}

extension WatchedDeletion {

    var displayTitle: String {
        switch self {
        case .never: L10n.never
        case .immediately: L10n.watchedDeletionImmediately
        case .afterOneDay: L10n.watchedDeletionOneDay
        case .afterSevenDays: L10n.watchedDeletionSevenDays
        }
    }
}
