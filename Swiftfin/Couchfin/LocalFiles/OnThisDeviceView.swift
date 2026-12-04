//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension NavigationRoute {

    static var onThisDevice: NavigationRoute {
        NavigationRoute(id: "onThisDevice") {
            OnThisDeviceView()
        }
    }
}

extension TabItem {

    static let onThisDeviceID = "on-this-device"

    static var onThisDevice: TabItem {
        TabItem(
            id: onThisDeviceID,
            title: L10n.onThisDevice,
            systemImage: "internaldrive"
        ) {
            OnThisDeviceView()
        }
    }
}

/// Videos stored on this device: picked from Files/iCloud, opened from other apps, or copied into
/// Couchfin's folder. Plays signed in or signed out.
struct OnThisDeviceView: View {

    @Router
    private var router

    private let library = LocalMediaLibrary.shared

    @State
    private var isImporting = false
    @State
    private var fileToRemove: LocalMediaFile?
    @State
    private var errorMessage: String?

    @ContentBuilder
    var body: some View {
        content
            .navigationTitle(L10n.onThisDevice)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.addFiles, systemImage: "plus") {
                        isImporting = true
                    }
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: LocalMediaLibrary.importableTypes,
                allowsMultipleSelection: true
            ) { result in
                if case let .success(urls) = result {
                    library.add(urls: urls)
                }
            }
            .onAppear {
                library.isScreenVisible = true
                library.scanDocuments()
                playPendingFile()
            }
            .onDisappear {
                library.isScreenVisible = false
            }
            .onChange(of: library.pendingPlaybackFileID) {
                playPendingFile()
            }
            .confirmationDialog(
                removalTitle,
                isPresented: Binding(get: { fileToRemove != nil }, set: {
                    if !$0 {
                        fileToRemove = nil
                    }
                }),
                titleVisibility: .visible,
                presenting: fileToRemove
            ) { file in
                Button(library.isStoredInApp(file) ? L10n.delete : L10n.remove, role: .destructive) {
                    library.remove(file)
                }
            } message: { file in
                Text(library.isStoredInApp(file)
                    ? L10n.deleteLocalFileMessage
                    : L10n.removeLocalFileMessage)
            }
            .alert(
                L10n.unableToPlayVideo,
                isPresented: Binding(get: { errorMessage != nil }, set: {
                    if !$0 {
                        errorMessage = nil
                    }
                })
            ) {
                Button(L10n.ok, role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    @ContentBuilder
    private var content: some View {
        if library.files.isEmpty {
            ContentUnavailableView {
                Label(L10n.noVideosYet, systemImage: "internaldrive")
            } description: {
                Text(
                    L10n.onThisDeviceEmptyDescription
                )
            } actions: {
                Button(L10n.addFiles, systemImage: "plus") {
                    isImporting = true
                }
                .buttonStyle(.borderedProminent)
            }
            .refreshable {
                library.scanDocuments()
            }
        } else {
            List {
                let continueWatching = library.continueWatching

                if continueWatching.isNotEmpty {
                    Section(L10n.continueWatching) {
                        ForEach(continueWatching) { file in
                            row(for: file)
                        }
                    }
                }

                Section(L10n.files) {
                    ForEach(library.allFiles) { file in
                        row(for: file)
                    }
                }
            }
            .refreshable {
                library.scanDocuments()
            }
        }
    }

    private var removalTitle: String {
        guard let fileToRemove else { return "" }

        return library.isStoredInApp(fileToRemove)
            ? L10n.deleteLocalFileTitle(fileToRemove.displayName)
            : L10n.removeLocalFileTitle(fileToRemove.displayName)
    }

    private func row(for file: LocalMediaFile) -> some View {
        let progress = library.progress[file.id]
        let isWatched = progress?.isWatched == true

        return Button {
            play(file)
        } label: {
            LocalFileRow(file: file, progress: progress)
        }
        .foregroundStyle(.primary)
        .swipeActions(edge: .leading) {
            Button(isWatched ? L10n.unwatched : L10n.watched, systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            .tint(.accentColor)
        }
        .swipeActions(edge: .trailing) {
            Button(library.isStoredInApp(file) ? L10n.delete : L10n.remove, systemImage: "trash", role: .destructive) {
                fileToRemove = file
            }
        }
        .contextMenu {
            Button(L10n.play, systemImage: "play.fill") {
                play(file)
            }
            Button(isWatched ? L10n.markUnwatched : L10n.markWatched, systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            Button(library.isStoredInApp(file) ? L10n.delete : L10n.remove, systemImage: "trash", role: .destructive) {
                fileToRemove = file
            }
        }
    }

    /// Plays a file that arrived via "Open in Couchfin".
    private func playPendingFile() {
        guard let fileID = library.pendingPlaybackFileID, let file = library.file(id: fileID) else { return }

        library.pendingPlaybackFileID = nil
        play(file)
    }

    private func play(_ file: LocalMediaFile) {
        do {
            try LocalFilePlayback.play(file) { router.route(to: $0) }
        } catch {
            errorMessage = L10n.localFileOpenError(file.displayName)
        }
    }
}

private struct LocalFileRow: View {

    let file: LocalMediaFile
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
                    .font(.body)
                    .lineLimit(2)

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
        .padding(.vertical, 2)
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
        } else if let duration = progress?.durationSeconds {
            parts.append(Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
        }

        if let size = file.fileSize {
            parts.append(size.formatted(.byteCount(style: .file)))
        }

        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }
}
