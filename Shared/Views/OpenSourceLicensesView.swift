//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// Couchfin: Open Source Licenses screen. The list and texts come from
// Shared/Resources/Licenses.json, made by Tools/Couchfin/generate_licenses.py.

struct OpenSourceLicenses: Decodable {

    struct Section: Decodable {

        let id: String
        let items: [Item]
    }

    struct Item: Decodable, Hashable {

        let name: String
        let version: String?
        let license: String
        let url: String
        let texts: [String]
    }

    let sections: [Section]
    let texts: [String: String]

    static let bundled: OpenSourceLicenses = {
        guard let url = Bundle.main.url(forResource: "Licenses", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let licenses = try? JSONDecoder().decode(OpenSourceLicenses.self, from: data)
        else {
            assertionFailure("Licenses.json missing from the app bundle")
            return OpenSourceLicenses(sections: [], texts: [:])
        }

        return licenses
    }()

    func items(in sectionID: String) -> [Item] {
        sections.first { $0.id == sectionID }?.items ?? []
    }

    func text(for item: Item) -> String {
        item.texts.compactMap { texts[$0] }.joined(separator: "\n\n")
    }
}

struct OpenSourceLicensesView: View {

    #if !os(tvOS)
    @Environment(\.openURL)
    private var openURL
    #endif

    @Router
    private var router

    private let licenses = OpenSourceLicenses.bundled

    @ContentBuilder
    var body: some View {
        Form {
            Section {
                Text(L10n.openSourceLicensesPlayerNotice)
                    .font(.subheadline)

                #if !os(tvOS)
                ChevronButton(L10n.openSourceLicensesPlayerSource, external: true) {
                    openURL(.couchfinPlayerLibrarySource)
                }

                ChevronButton(L10n.openSourceLicensesAppSource, external: true) {
                    openURL(.couchfinGithub)
                }

                ChevronButton(L10n.openSourceLicensesRebuild, external: true) {
                    openURL(.couchfinPlayerRebuildGuide)
                }
                #endif
            } header: {
                Text(L10n.openSourceLicensesVideoPlayer)
            }

            // Player parts follow the notice without a header of their own.
            itemSection(nil, id: "player")

            itemSection(L10n.openSourceLicensesLicenseTexts, id: "licenseTexts")

            itemSection(L10n.openSourceLicensesApp, id: "app")
        }
        .navigationTitle(L10n.openSourceLicenses)
    }

    @ContentBuilder
    private func itemSection(_ title: String?, id: String) -> some View {
        Section {
            ForEach(licenses.items(in: id), id: \.self) { item in
                ChevronButton {
                    router.route(to: .openSourceLicense(item))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.name)

                        Text(verbatim: [item.version, item.license].compactMap(\.self).joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            if let title {
                Text(title)
            }
        }
    }
}

/// Shown inside the Settings sheet, which the system moves off the iPhone Duo fold by itself.
/// No `avoidingFold()` here: when the sheet moved to one half, the shift it had already applied
/// pushed the text out of the sheet (book fold, 2026-12-17).
struct OpenSourceLicenseTextView: View {

    #if !os(tvOS)
    @Environment(\.openURL)
    private var openURL
    #endif

    let item: OpenSourceLicenses.Item

    private var paragraphs: [String] {
        OpenSourceLicenses.bundled.text(for: item).components(separatedBy: "\n\n")
    }

    @ContentBuilder
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(verbatim: [item.version, item.license].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                #if !os(tvOS)
                if let url = URL(string: item.url) {
                    Button {
                        openURL(url)
                    } label: {
                        Label(item.url, systemImage: "arrow.up.forward")
                            .font(.subheadline)
                    }
                }
                #endif

                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(verbatim: paragraph)
                        .font(.callout)
                }
            }
            #if !os(tvOS)
            .textSelection(.enabled)
            #endif
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding()
        }
        .navigationTitle(item.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
