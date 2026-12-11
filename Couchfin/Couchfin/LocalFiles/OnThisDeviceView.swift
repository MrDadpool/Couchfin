//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

extension NavigationRoute {

    static var onThisDevice: NavigationRoute {
        NavigationRoute(id: "onThisDevice") {
            OnThisDeviceView()
        }
    }

    static func localFolder(_ folder: LocalFolderID) -> NavigationRoute {
        NavigationRoute(id: "localFolder-\(folder)") {
            OnThisDeviceView(folder: folder)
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
/// Couchfin's folder. Plays signed in or signed out. Browsed folder by folder so a big library stays short.
struct OnThisDeviceView: View {

    /// The folder shown; the top level by default.
    var folder: LocalFolderID = .root

    private var isRoot: Bool {
        folder == .root
    }

    @Router
    private var router

    private let library = LocalMediaLibrary.shared
    private let shareStore = NetworkShareStore.shared

    /// Couchfin: WebDAV shares are listed at the top level.
    private var shares: [NetworkShare] {
        isRoot ? shareStore.shares : []
    }

    @State
    private var isImporting = false
    /// The same picker adds either files or a folder.
    @State
    private var isImportingFolder = false
    @State
    private var fileToRemove: LocalMediaFile?
    @State
    private var shareToRemove: NetworkShare?
    @State
    private var errorMessage: String?

    @Injected(\.currentUserSession)
    private var userSession

    private var isSignedIn: Bool {
        userSession != nil
    }

    #if os(iOS)
    @ObservedObject
    private var downloads = Container.shared.downloadManager()

    /// Couchfin: the signed-in user's downloads show at the top level.
    private var showsDownloads: Bool {
        isRoot && isSignedIn && downloads.currentRecords.isNotEmpty
    }
    #else
    private let showsDownloads = false
    #endif

    @ContentBuilder
    var body: some View {
        content
            .navigationTitle(folder.name)
            .background(AppTheme.cinemaBackground)
            .toolbar {
                #if os(macOS)
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.addFolder, systemImage: "folder.badge.plus") {
                        importFolder()
                    }
                }
                #endif

                ToolbarItem(placement: .primaryAction) {
                    if isRoot {
                        Menu(L10n.addFiles, systemImage: "plus") {
                            Button(L10n.addFiles, systemImage: "doc.badge.plus") {
                                importFiles()
                            }
                            #if os(iOS)
                            // A whole folder (iCloud Drive, a USB drive) keeps next episodes and subtitle files
                            // reachable; a single picked file cannot see the files next to it.
                            Button(L10n.addFolder, systemImage: "folder.badge.plus") {
                                importFolder()
                            }
                            #endif
                            Button(L10n.addShare, systemImage: "externaldrive.badge.plus") {
                                router.route(to: .editNetworkShare(nil))
                            }
                        }
                    } else {
                        Button(L10n.addFiles, systemImage: "plus") {
                            importFiles()
                        }
                    }
                }

                // Signed in, Settings is a tab. Signed out there is no tab bar, so offer the app settings here.
                if !isSignedIn, isRoot {
                    ToolbarItem(placement: .secondaryAction) {
                        Button(L10n.settings, systemImage: "gearshape") {
                            router.route(to: .appSettings)
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: isImportingFolder ? [.folder] : LocalMediaLibrary.importableTypes,
                allowsMultipleSelection: true
            ) { result in
                if case let .success(urls) = result {
                    library.add(urls: urls)
                }
            }
            #if os(macOS)
            // Drop videos or folders from Finder anywhere on the list.
            .dropDestination(for: URL.self) { urls, _ in
                let fileURLs = urls.filter(\.isFileURL)
                guard fileURLs.isNotEmpty else { return false }

                library.add(urls: fileURLs)
                return true
            }
            #endif
            .onAppear {
                library.refresh()

                // "Open in Couchfin" is handled by the top level only.
                guard isRoot else { return }

                library.isScreenVisible = true
                playPendingFile()
            }
            .onDisappear {
                if isRoot {
                    library.isScreenVisible = false
                }
            }
            .onChange(of: library.pendingPlaybackFileID) {
                if isRoot {
                    playPendingFile()
                }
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
            .confirmationDialog(
                shareToRemove.map { L10n.removeShareTitle($0.name) } ?? "",
                isPresented: Binding(get: { shareToRemove != nil }, set: {
                    if !$0 {
                        shareToRemove = nil
                    }
                }),
                titleVisibility: .visible,
                presenting: shareToRemove
            ) { share in
                Button(L10n.remove, role: .destructive) {
                    shareStore.remove(share)
                }
            } message: { _ in
                Text(L10n.removeShareMessage)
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
        let contents = library.contents(of: folder)

        if contents.folders.isEmpty, contents.files.isEmpty, !showsDownloads, shares.isEmpty {
            ContentUnavailableView {
                Label(L10n.noVideosYet, systemImage: "internaldrive")
            } description: {
                #if os(macOS)
                Text(L10n.onThisDeviceEmptyDescriptionMac)
                #else
                Text(
                    L10n.onThisDeviceEmptyDescription
                )
                #endif
            } actions: {
                #if os(macOS)
                Button(L10n.addFolder, systemImage: "folder.badge.plus") {
                    importFolder()
                }
                .backport
                .buttonStyle(.glassProminent)

                Button(L10n.addFiles, systemImage: "plus") {
                    importFiles()
                }
                #else
                Button(L10n.addFiles, systemImage: "plus") {
                    importFiles()
                }
                // Same prominent style as the app's other primary buttons, so its label contrasts
                // with the accent color.
                .backport
                .buttonStyle(.glassProminent)

                if isRoot {
                    Button(L10n.addFolder, systemImage: "folder.badge.plus") {
                        importFolder()
                    }
                }
                #endif

                if isRoot {
                    Button(L10n.addShare, systemImage: "externaldrive.badge.plus") {
                        router.route(to: .editNetworkShare(nil))
                    }
                }
            }
            // In tabletop, the message would sit on the fold.
            .avoidingFold()
            .refreshable {
                library.refresh()
            }
        } else {
            List {
                #if os(iOS)
                if showsDownloads, let userSession {
                    OfflineBanner(serverName: userSession.server.name)
                }
                if showsDownloads {
                    DownloadsSection()
                }
                #endif

                let continueWatching = isRoot ? library.continueWatching : []

                if continueWatching.isNotEmpty {
                    Section(L10n.continueWatching) {
                        ForEach(continueWatching) { file in
                            row(for: file)
                        }
                    }
                }

                if shares.isNotEmpty {
                    Section(L10n.networkShares) {
                        ForEach(shares) { share in
                            shareRow(for: share)
                        }
                    }
                }

                if contents.folders.isNotEmpty {
                    Section(L10n.folders) {
                        ForEach(contents.folders) { summary in
                            Button {
                                router.route(to: .localFolder(summary.id))
                            } label: {
                                LocalFolderRow(summary: summary)
                            }
                            .foregroundStyle(.primary)
                            #if os(macOS)
                            .buttonStyle(.plain)
                            #endif
                            .swipeActions(edge: .trailing) {
                                if let sourceID = summary.id.addedFolderID {
                                    Button(L10n.removeFolder, systemImage: "minus.circle", role: .destructive) {
                                        library.removeFolderSource(id: sourceID)
                                    }
                                }
                            }
                            .contextMenu {
                                if let sourceID = summary.id.addedFolderID {
                                    #if os(macOS)
                                    Button(L10n.showInFinder, systemImage: "folder") {
                                        if let path = library.folderSource(id: sourceID)?.lastKnownPath {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                        }
                                    }
                                    #endif
                                    // Only stops listing it; nothing is deleted.
                                    Button(L10n.removeFolder, systemImage: "minus.circle", role: .destructive) {
                                        library.removeFolderSource(id: sourceID)
                                    }
                                }
                            }
                        }
                    }
                }

                if contents.files.isNotEmpty {
                    Section(L10n.files) {
                        ForEach(contents.files) { file in
                            row(for: file)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                library.refresh()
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
        .swipeActions(edge: .trailing) {
            if library.canRemove(file) {
                Button(library.isStoredInApp(file) ? L10n.delete : L10n.remove, systemImage: "trash", role: .destructive) {
                    fileToRemove = file
                }
            }
        }
        .contextMenu {
            Button(L10n.play, systemImage: "play.fill") {
                play(file)
            }
            Button(isWatched ? L10n.markUnwatched : L10n.markWatched, systemImage: isWatched ? "eye.slash" : "checkmark.circle") {
                library.setWatched(!isWatched, fileID: file.id)
            }
            #if os(macOS)
            if let path = file.lastKnownPath {
                Button(L10n.showInFinder, systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            #endif
            if library.canRemove(file) {
                Button(library.isStoredInApp(file) ? L10n.delete : L10n.remove, systemImage: "trash", role: .destructive) {
                    fileToRemove = file
                }
            }
        }
    }

    @ContentBuilder
    private func shareRow(for share: NetworkShare) -> some View {
        Button {
            router.route(to: .networkShareFolder(shareID: share.id, url: share.url, title: share.name))
        } label: {
            NetworkShareRow(share: share)
        }
        .foregroundStyle(.primary)
        #if os(macOS)
        .buttonStyle(.plain)
        #endif
        .listRowBackground(AppTheme.cinemaBackground)
        .swipeActions(edge: .trailing) {
            Button(L10n.remove, systemImage: "trash", role: .destructive) {
                shareToRemove = share
            }
        }
        .contextMenu {
            Button(L10n.editShare, systemImage: "pencil") {
                router.route(to: .editNetworkShare(share))
            }
            Button(L10n.remove, systemImage: "trash", role: .destructive) {
                shareToRemove = share
            }
        }
    }

    private func importFiles() {
        isImportingFolder = false
        isImporting = true
    }

    private func importFolder() {
        isImportingFolder = true
        isImporting = true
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

private struct NetworkShareRow: View {

    let share: NetworkShare

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.connected.to.line.below")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(share.name)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text(verbatim: share.displayAddress)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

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

private struct LocalFolderRow: View {

    let summary: LocalFolderSummary

    private var systemImage: String {
        summary.location == .iCloudDrive ? "icloud" : "folder"
    }

    private var locationTitle: String? {
        switch summary.location {
        case .couchfin, .addedFolder: nil
        case .iCloudDrive: L10n.iCloudDrive
        case .otherLocation: L10n.otherLocation
        }
    }

    @ContentBuilder
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(summary.name)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                if let locationTitle {
                    Text(locationTitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Text(summary.videoCount, format: .number)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()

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
        } else if let duration = progress?.durationSeconds {
            parts.append(Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
        }

        if let size = file.fileSize {
            parts.append(size.formatted(.byteCount(style: .file)))
        }

        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }
}
