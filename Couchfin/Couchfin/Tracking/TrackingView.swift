//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftData
import SwiftUI

extension NavigationRoute {

    static var trackingSearch: NavigationRoute {
        NavigationRoute(id: "trackingSearch", style: .sheet) {
            TrackingSearchView()
                .modelContainer(TrackingStore.container)
        }
    }

    static func trackedShow(_ show: TrackedShow) -> NavigationRoute {
        NavigationRoute(id: "trackedShow-\(show.key)") {
            TrackedShowView(show: show)
                .modelContainer(TrackingStore.container)
        }
    }

    static func trackingList(_ list: TrackingList) -> NavigationRoute {
        NavigationRoute(id: "trackingList-\(list.rawValue)") {
            TrackingListView(list: list)
                .modelContainer(TrackingStore.container)
        }
    }
}

extension TabItem {

    static var tracking: TabItem {
        TabItem(
            id: "tracking",
            title: L10n.tracking,
            systemImage: "list.bullet.rectangle"
        ) {
            TrackingView()
                .modelContainer(TrackingStore.container)
        }
    }
}

/// Couchfin: anime and TV David tracks. Upcoming episodes first, then what he is watching and wants to watch;
/// finished and dropped shows one tap away.
struct TrackingView: View {

    @Router
    private var router

    @Query(sort: \TrackedShow.updatedAt, order: .reverse)
    private var shows: [TrackedShow]

    private var upcoming: [TrackedShow] {
        shows
            .filter { ($0.list == .watching || $0.list == .wantToWatch) && $0.upcomingAirDate != nil }
            .sorted { ($0.upcomingAirDate ?? .distantFuture) < ($1.upcomingAirDate ?? .distantFuture) }
    }

    private func shows(in list: TrackingList) -> [TrackedShow] {
        shows.filter { $0.list == list }
    }

    @ContentBuilder
    var body: some View {
        content
            .navigationTitle(L10n.tracking)
            .background(AppTheme.cinemaBackground)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.trackingAddShow, systemImage: "plus") {
                        router.route(to: .trackingSearch)
                    }
                }
            }
            .task {
                await TrackingStore.shared.refreshAll()
            }
            .refreshable {
                await TrackingStore.shared.refreshAll(force: true)
            }
    }

    @ContentBuilder
    private var content: some View {
        if shows.isEmpty {
            ContentUnavailableView {
                Label(L10n.trackingEmptyTitle, systemImage: "list.bullet.rectangle")
            } description: {
                Text(L10n.trackingEmptyMessage)
            } actions: {
                Button(L10n.trackingAddShow, systemImage: "magnifyingglass") {
                    router.route(to: .trackingSearch)
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            List {
                if upcoming.isNotEmpty {
                    Section(L10n.trackingUpcoming) {
                        ForEach(upcoming) { show in
                            showButton(show, showsAirDate: true)
                        }
                    }
                }

                ForEach([TrackingList.watching, .wantToWatch]) { list in
                    let listShows = shows(in: list)
                    if listShows.isNotEmpty {
                        Section(list.displayTitle) {
                            ForEach(listShows) { show in
                                showButton(show, showsAirDate: false)
                            }
                        }
                    }
                }

                Section {
                    ForEach([TrackingList.completed, .dropped]) { list in
                        Button {
                            router.route(to: .trackingList(list))
                        } label: {
                            LabeledContent {
                                Text(shows(in: list).count, format: .number)
                            } label: {
                                Label(list.displayTitle, systemImage: list.systemImage)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    @ContentBuilder
    private func showButton(_ show: TrackedShow, showsAirDate: Bool) -> some View {
        Button {
            router.route(to: .trackedShow(show))
        } label: {
            TrackedShowRow(show: show, showsAirDate: showsAirDate)
        }
        .foregroundStyle(.primary)
    }
}

/// Finished or dropped shows.
struct TrackingListView: View {

    @Router
    private var router

    let list: TrackingList

    @Query(sort: \TrackedShow.updatedAt, order: .reverse)
    private var shows: [TrackedShow]

    @ContentBuilder
    var body: some View {
        List {
            ForEach(shows.filter { $0.list == list }) { show in
                Button {
                    router.route(to: .trackedShow(show))
                } label: {
                    TrackedShowRow(show: show, showsAirDate: false)
                }
                .foregroundStyle(.primary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.cinemaBackground)
        .navigationTitle(list.displayTitle)
    }
}

struct TrackedShowRow: View {

    let show: TrackedShow
    let showsAirDate: Bool

    private var progress: String? {
        guard show.episode > 0 else { return nil }

        if show.isAnime {
            if let total = show.totalEpisodes {
                return L10n.trackingEpisodeOfTotal(show.episode, total)
            }
            return L10n.episodeNumber(show.episode)
        }
        return L10n.trackingSeasonEpisode(show.season, show.episode)
    }

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            TrackingPoster(url: show.poster)
                .frame(width: 50)

            VStack(alignment: .leading, spacing: 4) {
                Text(show.title)
                    .font(.headline)
                    .lineLimit(2)

                if showsAirDate, let airDate = show.upcomingAirDate {
                    Text(
                        [TrackingStore.shared.episodeLabel(for: show), airDate.formatted(.dateTime.weekday().month().day().hour().minute())]
                            .compactMap(\.self)
                            .joined(separator: " · ")
                    )
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                } else if let progress {
                    Text(progress)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if show.isRetiredSource {
                    Label(L10n.trackingNoLongerUpdated, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

struct TrackingPoster: View {

    let url: URL?

    @ContentBuilder
    var body: some View {
        ImageView(url)
            .placeholder { _ in
                Color.secondarySystemFill
            }
            .failure {
                Color.secondarySystemFill
                    .overlay {
                        Image(systemName: "tv")
                            .foregroundStyle(.secondary)
                    }
            }
            .aspectRatio(2 / 3, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
