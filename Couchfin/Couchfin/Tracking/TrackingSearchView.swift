//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftData
import SwiftUI

/// Couchfin: find a TV show (TVmaze) or anime (AniList) and add it to a list.
struct TrackingSearchView: View {

    @Environment(\.dismiss)
    private var dismiss

    @Query
    private var tracked: [TrackedShow]

    @State
    private var source: TrackingSource = .tvmaze
    @State
    private var query = ""
    @State
    private var results: [CatalogShow] = []
    @State
    private var isSearching = false
    @State
    private var error: Error?

    private func trackedShow(for show: CatalogShow) -> TrackedShow? {
        tracked.first { $0.key == show.key }
    }

    @ContentBuilder
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(L10n.trackingSource, selection: $source) {
                        ForEach(TrackingSource.allCases) { source in
                            Text(source.displayTitle).tag(source)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }

                if isSearching {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                ForEach(results) { show in
                    resultRow(show)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.cinemaBackground)
            .navigationTitle(L10n.trackingAddShow)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, prompt: L10n.trackingSearchPrompt)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.close, systemImage: "xmark") {
                        dismiss()
                    }
                }
            }
            .task(id: "\(source.rawValue)|\(query)") {
                await search()
            }
            .errorMessage($error)
        }
    }

    private func search() async {
        let query = query
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            return
        }

        // Typing: wait for a pause before asking the catalog.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }

        isSearching = true
        defer { isSearching = false }

        do {
            let found = try await ShowCatalog.search(query, in: source)
            guard !Task.isCancelled else { return }

            results = found
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }

            self.error = error
        }
    }

    private func resultRow(_ show: CatalogShow) -> some View {
        let existing = trackedShow(for: show)

        return Menu {
            ForEach(TrackingList.allCases) { list in
                Button(list.displayTitle, systemImage: existing?.list == list ? "checkmark" : list.systemImage) {
                    TrackingStore.shared.track(show, in: list)
                    #if os(iOS)
                    UIDevice.feedback(.success)
                    #endif
                }
            }
        } label: {
            HStack(spacing: 12) {
                TrackingPoster(url: show.posterURL)
                    .frame(width: 50)

                VStack(alignment: .leading, spacing: 4) {
                    Text(show.title)
                        .font(.headline)
                        .lineLimit(2)

                    Text(
                        [show.year.map(String.init), show.network, show.airing.displayTitle]
                            .compactMap(\.self)
                            .joined(separator: " · ")
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    if let existing {
                        Label(existing.list.displayTitle, systemImage: existing.list.systemImage)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }

                Spacer(minLength: 0)

                Image(systemName: existing == nil ? "plus.circle" : "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.primary)
    }
}
