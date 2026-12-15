//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftData
import SwiftUI

/// Couchfin: one tracked show: its list, where David is, the next episode and its notification.
struct TrackedShowView: View {

    @Router
    private var router

    @Bindable
    var show: TrackedShow

    /// TV only: episodes per season, so progress moves into the next season.
    @State
    private var episodesPerSeason: [Int: Int] = [:]

    private var listBinding: Binding<TrackingList> {
        Binding {
            show.list
        } set: { list in
            show.list = list
            changed()
        }
    }

    private var nextEpisodeLabel: String? {
        TrackingStore.shared.episodeLabel(for: show)
    }

    @ContentBuilder
    var body: some View {
        Form {
            Section {
                header
            }
            .listRowBackground(Color.clear)

            Section {
                Picker(L10n.trackingList, selection: listBinding) {
                    ForEach(TrackingList.allCases) { list in
                        Label(list.displayTitle, systemImage: list.systemImage).tag(list)
                    }
                }
            }

            progressSection

            if let airDate = show.upcomingAirDate {
                Section(L10n.trackingNextEpisode) {
                    LabeledContent {
                        Text(airDate, format: .dateTime.weekday().month().day().hour().minute())
                    } label: {
                        Text(nextEpisodeLabel ?? L10n.trackingNextEpisode)
                        if let title = show.nextEpisodeTitle {
                            Text(title)
                        }
                    }

                    Toggle(L10n.trackingNotifyOnRelease, isOn: $show.notifiesOnRelease)
                        .onChange(of: show.notifiesOnRelease) {
                            changed()
                        }
                }
            }

            if let overview = show.overview, overview.isNotEmpty {
                Section(L10n.overview) {
                    Text(overview)
                        .font(.callout)
                }
            }

            Section {
                Button(L10n.trackingRemove, systemImage: "trash", role: .destructive) {
                    TrackingStore.shared.remove(show)
                    router.dismiss()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.cinemaBackground)
        .navigationTitle(show.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            guard !show.isRetiredSource else { return }

            episodesPerSeason = await (try? ShowCatalog.episodesPerSeason(tvmazeID: show.externalID)) ?? [:]
        }
    }

    @ContentBuilder
    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            TrackingPoster(url: show.poster)
                .frame(width: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text(show.title)
                    .font(.title2)
                    .fontWeight(.semibold)

                Text(
                    [show.year.map(String.init), show.network, show.airing.displayTitle]
                        .compactMap(\.self)
                        .joined(separator: " · ")
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)

                if show.isRetiredSource {
                    Label(L10n.trackingNoLongerUpdated, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Link(destination: show.source.pageURL(id: show.externalID)) {
                        Label(L10n.trackingDataFrom(show.source.siteName), systemImage: "tv")
                    }
                    .font(.caption)
                }
            }
        }
    }

    @ContentBuilder
    private var progressSection: some View {
        Section(L10n.trackingProgress) {
            if show.isAnime {
                Stepper(value: episodeBinding, in: 0 ... max(show.totalEpisodes ?? 9999, 1)) {
                    if let total = show.totalEpisodes {
                        Text(L10n.trackingEpisodeOfTotal(show.episode, total))
                    } else {
                        Text(L10n.episodeNumber(show.episode))
                    }
                }
            } else {
                Stepper(value: seasonBinding, in: 1 ... 999) {
                    LabeledContent(L10n.season) {
                        Text(show.season, format: .number)
                    }
                }

                Stepper(value: episodeBinding, in: 0 ... 999) {
                    LabeledContent(L10n.episode) {
                        Text(show.episode, format: .number)
                    }
                }
            }

            Button(L10n.trackingMarkNextWatched, systemImage: "checkmark.circle") {
                show.markNextWatched(episodesInSeason: episodesPerSeason[show.season])
                changed()
                #if os(iOS)
                UIDevice.feedback(.success)
                #endif
            }
        }
    }

    private var seasonBinding: Binding<Int> {
        Binding {
            show.season
        } set: { season in
            show.season = season
            show.episode = 0
            show.updatedAt = .now
            changed()
        }
    }

    private var episodeBinding: Binding<Int> {
        Binding {
            show.episode
        } set: { episode in
            show.episode = episode
            show.updatedAt = .now
            changed()
        }
    }

    private func changed() {
        TrackingStore.shared.save()
        TrackingStore.shared.scheduleNotification(for: show)
    }
}
