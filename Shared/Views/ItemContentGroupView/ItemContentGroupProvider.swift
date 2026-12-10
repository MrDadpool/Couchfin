//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import Get
import JellyfinAPI
import SwiftUI

final class ItemContentGroupProvider: ViewModel, ContentGroupProvider {

    @SharedBaseItem
    private(set) var item: BaseItemDto
    @SharedBaseItems
    private(set) var localTrailers: [BaseItemDto] = []
    @OptionalSharedBaseItem
    private(set) var randomBackdropItem: BaseItemDto?

    @Published
    var isPresentingDeleteConfirmation = false
    /// Couchfin: the Download sheet (iPhone/iPad).
    @Published
    var isPresentingDownloadOptions = false
    @Published
    private(set) var playbackIntent: PlaybackIntent?

    let id: String

    /// Couchfin: tags the light refresh below so its own store writes don't ask for a rebuild.
    private let playbackRefreshSource = UUID()
    private var playbackRefreshTask: Task<Void, Never>?

    var displayTitle: String {
        item.displayTitle
    }

    var refreshRequests: AnyPublisher<ContentGroupRefreshRequest, Never> {
        guard let store = userSession?.items else {
            return Combine.Empty().eraseToAnyPublisher()
        }

        return store.changes
            .compactMap { [weak self, weak store] change -> ContentGroupRefreshRequest? in
                guard let self, case let .updated(update) = change else { return nil }

                // Couchfin: writes from the light refresh below never trigger another refresh.
                guard ContentGroupRefreshRequest.currentSource != self.playbackRefreshSource else { return nil }

                if update.itemID == self.id, update.metadataChanged {
                    return ContentGroupRefreshRequest()
                }

                // Series and season playback selection depends on their children's progress
                guard self.item.type == .series || self.item.type == .season,
                      update.userDataChanged else { return nil }

                let changedItem = store?[update.itemID]?.value

                if update.itemID == self.id || changedItem?.type == nil {
                    return ContentGroupRefreshRequest()
                }

                // Couchfin: an episode's watched state or progress changed. Its card already shows the
                // change from the shared store; rebuilding every section would replace the episode row
                // (placeholders, reload, scroll back to Next Up), so only refresh the play button.
                if changedItem?.seriesID == self.id || changedItem?.seasonID == self.id {
                    self.schedulePlaybackRefresh()
                }

                return nil
            }
            .eraseToAnyPublisher()
    }

    init(item: BaseItemDto) {
        self.id = item.id ?? "Unknown"
        self.item = item
        super.init()
    }

    init(id: String) {
        self.id = id
        self.item = .init(id: id)
        super.init()
    }

    func makeGroups(environment: Empty) async throws -> [any ContentGroup] {
        let userSession = try requireUserSession()
        let entry = try await userSession.getFullItem(item)
        let fullItem = entry.snapshot

        let newPlaybackIntent = try await resolvePlaybackIntent(
            for: fullItem,
            userSession: userSession
        )

        let newLocalTrailers = try? await localTrailers(for: fullItem)
        let newRandomBackdropItem = try? await randomBackdropItem(for: fullItem)

        guard $item.value != nil, let fullItem = entry.value else { throw ItemStore.StoreError.itemUnavailable }

        $item = entry
        localTrailers = newLocalTrailers ?? []
        playbackIntent = newPlaybackIntent
        randomBackdropItem = newRandomBackdropItem

        return try await _makeGroups(
            item: fullItem,
            itemID: id
        )
    }

    @ContentGroupBuilder
    private func _makeGroups(item: BaseItemDto, itemID: String) async throws -> [any ContentGroup] {
        if let birthday = item.birthday?.formatted(date: .long, time: .omitted) {
            LabeledContentGroup(
                L10n.born,
                value: birthday
            )
        }

        if let deathday = item.deathday?.formatted(date: .long, time: .omitted) {
            LabeledContentGroup(
                L10n.died,
                value: deathday
            )
        }

        if let birthplace = item.birthplace {
            LabeledContentGroup(
                L10n.birthplace,
                value: birthplace
            )
        }

        switch item.type {
        case .season, .series:
            SeriesEpisodeContentGroup(
                parent: item,
                playButtonItem: playbackIntent?.item
            )

        default:
            []
        }

        if let genres = item.itemGenres, genres.isNotEmpty {
            PillGroup(
                displayTitle: L10n.genres,
                id: "genres",
                elements: genres
            ) { router, element in
                router.route(
                    to: .contentGroup(
                        provider: ItemTypeContentGroupProvider(
                            itemTypes: [
                                BaseItemKind.movie,
                                .series,
                                .boxSet,
                                .episode,
                                .musicVideo,
                                .video,
                                .liveTvProgram,
                                .tvChannel,
                                .person,
                            ],
                            parent: BaseItemDto(name: element.displayTitle),
                            environment: .init(filters: .init(genres: [element]))
                        )
                    )
                )
            }
        }

        if let studios = item.studios, studios.isNotEmpty {
            PillGroup(
                displayTitle: L10n.studios,
                id: "studios",
                elements: studios
            ) { router, element in
                router.route(
                    to: .contentGroup(
                        provider: ItemTypeContentGroupProvider(
                            itemTypes: [
                                BaseItemKind.movie,
                                .series,
                                .boxSet,
                                .episode,
                                .musicVideo,
                                .video,
                                .liveTvProgram,
                                .tvChannel,
                                .person,
                            ],
                            parent: BaseItemDto(id: element.id, name: element.displayTitle, type: .studio)
                        )
                    )
                )
            }
        }

        switch item.type {
        case .movie:
            if item.partCount ?? 0 > 1 {
                PosterGroup(
                    id: "additional-parts",
                    library: AdditionalPartsLibrary(itemID: itemID),
                    posterDisplayType: .landscape,
                    posterSize: .small
                )
            }

        case .boxSet, .person, .musicArtist:
            try await ItemTypeContentGroupProvider(
                itemTypes: BaseItemKind.supportedCases
                    .appending(.episode)
                    .appending(.person),
                parent: item
            )
            .makeGroups(environment: .default)

        case .series:
            try await ItemTypeContentGroupProvider(
                itemTypes: [.season],
                parent: item
            )
            .makeGroups(environment: .default)

        case .channel, .liveTvChannel, .tvChannel:
            PosterGroup(
                id: "channel-programs",
                library: ChannelScheduleLibrary(channel: item),
                posterDisplayType: .landscape,
                posterSize: .small
            )

        default:
            []
        }

        if item.type == .episode {
            PosterGroup(
                library: StaticMediaLibrary(
                    title: L10n.season,
                    id: "seasons",
                    elements: [BaseItemDto(
                        id: item.seasonID,
                        imageTags: item.parentPrimaryImageItemID == item.seasonID
                            ? item.parentPrimaryImageTag.map { [ImageType.primary.rawValue: $0] }
                            : nil,
                        name: item.seasonName,
                        parentBackdropImageTags: item.parentBackdropImageTags,
                        parentBackdropItemID: item.parentBackdropItemID,
                        parentThumbImageTag: item.parentThumbImageTag,
                        parentThumbItemID: item.parentThumbItemID,
                        seriesID: item.seriesID,
                        seriesName: item.seriesName,
                        seriesPrimaryImageTag: item.seriesPrimaryImageTag,
                        seriesThumbImageTag: item.seriesThumbImageTag,
                        type: .season
                    )]
                ),
                posterSize: .small,
                environment: .init(isHeaderButtonEnabled: false)
            )
        }

        if let castAndCrew = item.mergedPeople, castAndCrew.isNotEmpty {
            PosterGroup(
                id: "cast-and-crew",
                library: StaticLibrary(
                    title: L10n.castAndCrew.localizedCapitalized,
                    id: "cast-and-crew",
                    elements: castAndCrew
                ),
                posterDisplayType: .portrait,
                posterSize: .small
            )
        }

        PosterGroup(
            id: "special-features",
            library: SpecialFeaturesLibrary(itemID: itemID),
            posterDisplayType: .landscape,
            posterSize: .small
        )

        if Defaults[.Customization.shouldShowRecommendations] {
            PosterGroup(
                id: "similar-items",
                library: SimilarItemsLibrary(itemID: itemID, itemType: item.type),
                posterDisplayType: .landscape,
                posterSize: .small
            )
        }

        AboutItemGroup(
            displayTitle: L10n.about,
            id: "about",
            item: item
        )
    }

    @Published
    var actionError: Error?

    func toggleIsFavorite() async {
        do {
            let session = try requireUserSession()
            try await session.setFavorite($item, to: item.userData?.isFavorite != true)
        } catch {
            actionError = error
        }
    }

    /// Couchfin: re-reads this series or season and its Next Up item once child changes settle.
    private func schedulePlaybackRefresh() {
        playbackRefreshTask?.cancel()
        playbackRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled else { return }

            await self.refreshPlayback()
        }
    }

    private func refreshPlayback() async {
        guard let userSession else { return }

        await ContentGroupRefreshRequest.$currentSource.withValue(playbackRefreshSource) {
            do {
                let entry = try await userSession.getFullItem(item)
                let newIntent = try await resolvePlaybackIntent(for: entry.snapshot, userSession: userSession)
                try Task.checkCancellation()

                guard $item.value != nil, entry.value != nil else { return }

                $item = entry
                playbackIntent = newIntent
            } catch {
                logger.debug("Playback refresh failed: \(error.localizedDescription)")
            }
        }
    }

    func toggleIsPlayed() async {
        await setIsPlayed(item.userData?.isPlayed != true)
    }

    func setIsPlayed(_ isPlayed: Bool) async {
        do {
            let session = try requireUserSession()
            try await session.setPlayed($item, to: isPlayed)
        } catch {
            actionError = error
        }
    }

    enum PlaybackSelection {

        case mediaSource(MediaSourceInfo?)
        case audioStreamIndex(Int?)
        case subtitleStreamIndex(Int?)
        case bitrate(PlaybackBitrate)
        /// Couchfin: maximum resolution, from the Quality button.
        case resolution(PlaybackResolution)
    }

    func select(_ selection: PlaybackSelection) {
        guard var intent = playbackIntent else { return }

        switch selection {
        case let .mediaSource(source):
            intent.configuration.selectMediaSource(id: source?.id)
        case let .audioStreamIndex(index):
            intent.configuration.selectTracks(audio: index ?? -1)
        case let .subtitleStreamIndex(index):
            intent.configuration.selectTracks(subtitle: index ?? -1)
        case let .bitrate(bitrate):
            intent.configuration.requestedBitrate = bitrate
        case let .resolution(resolution):
            intent.configuration.maxResolution = resolution
        }

        playbackIntent = intent
    }

    private func resolvePlaybackIntent(
        for item: BaseItemDto,
        userSession: UserSession
    ) async throws -> PlaybackIntent? {
        let playbackItem: BaseItemDto? = switch item.type {
        case .series:
            if let nextUp = try await nextUpItem(for: item) {
                nextUp
            } else if let resumeItem = try await resumeItem(for: item) {
                resumeItem
            } else {
                try await firstAvailableItem(for: item)
            }

        case .season:
            if let resumeItem = try await resumeItem(for: item) {
                resumeItem
            } else {
                try await firstAvailableItem(for: item)
            }

        default:
            item.isPlayable ? item : nil
        }

        guard let playbackItem else { return nil }

        if item.type == .series || item.type == .season {
            let entry = try await userSession.getFullItem(playbackItem)

            // Keep the record alive until the playback intent takes ownership
            return withExtendedLifetime(entry) {
                entry.snapshot.getPlaybackIntent(userSession: userSession)
            }
        }

        return playbackItem.getPlaybackIntent(userSession: userSession)
    }

    private func nextUpItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetNextUpParameters()
        parameters.seriesID = item.id

        let request = Paths.getNextUp(parameters: parameters)
        let response = try await send(request)

        guard let item = response.value.items?.first, !item.isMissing else {
            return nil
        }

        return item
    }

    private func resumeItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetResumeItemsParameters()
        parameters.limit = 1
        parameters.parentID = item.id

        let request = Paths.getResumeItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }

    private func firstAvailableItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetItemsParameters()
        parameters.includeItemTypes = [.episode]
        parameters.isMissing = false
        parameters.isRecursive = true
        parameters.limit = 1
        parameters.parentID = item.id
        parameters.sortOrder = [.ascending]

        let request = Paths.getItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }

    private func localTrailers(for item: BaseItemDto) async throws -> [BaseItemDto] {
        guard let itemID = item.id else { return [] }

        let request = try Paths.getLocalTrailers(itemID: itemID, userID: authenticatedUser.id)
        let response = try await send(request)

        return response.value
    }

    private func randomBackdropItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        guard item.type == .person || item.type == .musicArtist || item.type == .boxSet else {
            return nil
        }

        var parameters = Paths.GetItemsParameters()
        parameters.includeItemTypes = [.movie, .series]
        parameters.isRecursive = true
        parameters.limit = 1
        parameters.sortBy = [.random]
        parameters.userID = try authenticatedUser.id

        switch item.libraryType {
        case .boxSet, .collectionFolder, .userView:
            parameters.parentID = item.id
        case .person:
            parameters.personIDs = item.id.map { [$0] }
        default:
            parameters.parentID = item.id
        }

        let request = Paths.getItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }
}
