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
            title: "On This Device",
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
            .navigationTitle("On This Device")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Files", systemImage: "plus") {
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
                Button(library.isStoredInApp(file) ? "Delete" : "Remove", role: .destructive) {
                    library.remove(file)
                }
            } message: { file in
                Text(library.isStoredInApp(file)
                    ? "This deletes the video from this device."
                    : "The video stays in Files. Only its watched state and resume point are removed from Couchfin.")
            }
            .alert(
                "Can't Play Video",
                isPresented: Binding(get: { errorMessage != nil }, set: {
                    if !$0 {
                        errorMessage = nil
                    }
                })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    @ContentBuilder
    private var content: some View {
        if library.files.isEmpty {
            ContentUnavailableView {
                Label("No Videos Yet", systemImage: "internaldrive")
            } description: {
                Text(
                    "Add videos from Files or iCloud Drive, share them to Couchfin, or copy them into On My iPhone › Couchfin (Finder on a Mac works too)."
                )
            } actions: {
                Button("Add Files", systemImage: "plus") {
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
                    Section("Continue Watching") {
                        ForEach(continueWatching) { file in
                            row(for: file)
                        }
                    }
                }

                Section("Files") {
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

        return library.isStoredInApp(fileToRemove) ? "Delete \(fileToRemove.displayName)?" : "Remove \(fileToRemove.displayName)?"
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
            Button(isWatched ? "Unwatched" : "Watched", systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            .tint(.accentColor)
        }
        .swipeActions(edge: .trailing) {
            Button(library.isStoredInApp(file) ? "Delete" : "Remove", systemImage: "trash", role: .destructive) {
                fileToRemove = file
            }
        }
        .contextMenu {
            Button("Play", systemImage: "play.fill") {
                play(file)
            }
            Button(isWatched ? "Mark Unwatched" : "Mark Watched", systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            Button(library.isStoredInApp(file) ? "Delete" : "Remove", systemImage: "trash", role: .destructive) {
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
            errorMessage = "\(file.displayName) could not be opened. It may have been moved or deleted. Remove it and add it again."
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
            parts.append("Watched")
        } else if let progress, progress.isInProgress {
            if let duration = progress.durationSeconds, duration > progress.positionSeconds {
                parts.append(Duration.seconds(duration - progress.positionSeconds)
                    .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) + " left")
            } else {
                parts.append("In progress")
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
