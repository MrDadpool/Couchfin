//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension NavigationRoute {

    static func networkShareFolder(shareID: String, url: URL, title: String) -> NavigationRoute {
        NavigationRoute(id: "networkShare-\(shareID)-\(url.absoluteString)") {
            ShareBrowserView(shareID: shareID, folderURL: url, title: title)
        }
    }

    static func editNetworkShare(_ share: NetworkShare?) -> NavigationRoute {
        NavigationRoute(id: "editNetworkShare-\(share?.id ?? "new")", style: .sheet) {
            EditNetworkShareView(share: share)
        }
    }
}

/// One folder of a WebDAV share: its subfolders and the videos in it. Videos play in the device-file player.
struct ShareBrowserView: View {

    let shareID: String
    let folderURL: URL
    let title: String

    @Router
    private var router

    @State
    private var folders: [WebDAVEntry] = []
    @State
    private var videos: [ShareFile] = []
    @State
    private var isLoading = true
    @State
    private var error: WebDAVError?

    private let library = LocalMediaLibrary.shared
    private let store = NetworkShareStore.shared

    private var share: NetworkShare? {
        store.share(id: shareID)
    }

    private var isShareRoot: Bool {
        share.map { $0.url.withTrailingSlash == folderURL.withTrailingSlash } ?? false
    }

    @ContentBuilder
    var body: some View {
        content
            .navigationTitle(title)
            .background(AppTheme.cinemaBackground)
            .toolbar {
                if isShareRoot, let share {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L10n.editShare, systemImage: "pencil") {
                            router.route(to: .editNetworkShare(share))
                        }
                    }
                }
            }
            .task(id: store.share(id: shareID)) {
                await load()
            }
    }

    @ContentBuilder
    private var content: some View {
        if isLoading, folders.isEmpty, videos.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error, folders.isEmpty, videos.isEmpty {
            ContentUnavailableView {
                Label(title, systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.localizedDescription)
            } actions: {
                Button(L10n.retry) {
                    Task { await load() }
                }
                .backport
                .buttonStyle(.glassProminent)

                if case .unauthorized = error, let share {
                    Button(L10n.editShare) {
                        router.route(to: .editNetworkShare(share))
                    }
                }
            }
            .avoidingFold()
        } else if folders.isEmpty, videos.isEmpty {
            ContentUnavailableView(L10n.noVideosInFolder, systemImage: "folder")
                .avoidingFold()
                .refreshable { await load() }
        } else {
            List {
                if folders.isNotEmpty {
                    Section(L10n.folders) {
                        ForEach(folders) { folder in
                            Button {
                                router.route(to: .networkShareFolder(shareID: shareID, url: folder.url, title: folder.name))
                            } label: {
                                ShareFolderRow(name: folder.name)
                            }
                            .foregroundStyle(.primary)
                            #if os(macOS)
                            .buttonStyle(.plain)
                            #endif
                            .listRowBackground(AppTheme.cinemaBackground)
                        }
                    }
                }

                if videos.isNotEmpty {
                    Section(L10n.files) {
                        ForEach(videos, id: \.id) { file in
                            row(for: file)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await load()
            }
        }
    }

    private func row(for file: ShareFile) -> some View {
        let progress = library.progress[file.id]
        let isWatched = progress?.isWatched == true
        let hasHistory = isWatched || progress?.isInProgress == true

        return Button {
            play(file)
        } label: {
            ShareFileRow(file: file, progress: progress)
        }
        .foregroundStyle(.primary)
        #if os(macOS)
        .buttonStyle(.plain)
        #endif
        .listRowBackground(AppTheme.cinemaBackground)
        .swipeActions(edge: .leading) {
            Button(isWatched ? L10n.unwatched : L10n.watched, systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            .tint(.accentColor)
        }
        .contextMenu {
            Button(L10n.play, systemImage: "play.fill") {
                play(file)
            }
            if !isWatched {
                Button(L10n.markWatched, systemImage: "checkmark.circle") {
                    library.setWatched(true, fileID: file.id)
                }
            }
            if hasHistory {
                Button(L10n.markUnwatched, systemImage: "eye.slash") {
                    library.setWatched(false, fileID: file.id)
                }
            }
        }
    }

    private func play(_ file: ShareFile) {
        SharePlayback.play(file) { router.route(to: $0) }
    }

    private func load() async {
        guard let share else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let client = WebDAVClient(root: share.url, credentials: store.credentials(for: share))
            let entries = try await client.list(folderURL)
            folders = entries.filter(\.isFolder)
            videos = ShareFileRegistry.shared.register(entries, shareID: shareID)
            error = nil
        } catch let failure as WebDAVError {
            error = failure
        } catch {
            self.error = .unreachable(error)
        }
    }
}

private struct ShareFolderRow: View {

    let name: String

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            Text(name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct ShareFileRow: View {

    let file: ShareFile
    let progress: LocalPlaybackProgress?

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: progress?.isWatched == true ? "checkmark.circle.fill" : "play.circle")
                .font(.title2)
                .foregroundStyle(progress?.isWatched == true ? Color.secondary : Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(file.displayName)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let fraction = progress?.fractionWatched, progress?.isInProgress == true {
                    ProgressView(value: fraction)
                        .tint(.accentColor)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []

        if progress?.isWatched == true {
            parts.append(L10n.watched)
        } else if let progress, progress.isInProgress {
            if let duration = progress.durationSeconds, duration > progress.positionSeconds {
                parts.append(L10n.localTimeLeft(
                    Duration.seconds(duration - progress.positionSeconds)
                        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
                ))
            } else {
                parts.append(L10n.inProgress)
            }
        }

        if let size = file.entry.size {
            parts.append(size.formatted(.byteCount(style: .file)))
        }

        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }
}
