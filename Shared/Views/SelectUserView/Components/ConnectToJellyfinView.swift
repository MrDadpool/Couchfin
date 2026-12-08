//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension SelectUserView {

    struct ConnectToJellyfinView: View {

        @Router
        private var router

        @Environment(\.verticalSizeClass)
        private var verticalSizeClass

        /// Couchfin: room left above the invitation for the artwork. A short window, such as an
        /// iPhone on its side, keeps the actions on screen instead.
        private func artworkGap(height: CGFloat) -> CGFloat {
            verticalSizeClass == .compact ? 0 : height * 0.25
        }

        @ContentBuilder
        var body: some View {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: AppTheme.cinemaSpacing) {
                        brand

                        Spacer(minLength: artworkGap(height: geometry.size.height))

                        invitation
                        actions
                    }
                    .padding(AppTheme.cinemaSpacing)
                    .frame(maxWidth: AppTheme.cinemaReadableWidth, alignment: .leading)
                    .frame(minHeight: geometry.size.height, alignment: .bottomLeading)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .background(alignment: .top) {
                    // Couchfin: the artwork runs under the safe areas, so it is sized to include
                    // them. Otherwise it stops short beside the Dynamic Island on its side.
                    artwork(size: CGSize(
                        width: geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing,
                        height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
                    ))
                }
            }
            .foregroundStyle(.white)
            .background(AppTheme.cinemaArtworkBackground)
        }

        @ContentBuilder
        private var brand: some View {
            HStack(spacing: 12) {
                Image(.couchfinLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                Text(verbatim: "Couchfin")
                    .font(.title2.weight(.heavy))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        @ContentBuilder
        private var invitation: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.couchfinWelcomeHeadline)
                    .font(AppTheme.cinemaTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                Text(L10n.couchfinWelcomeDescription)
                    .font(.body)
                    .foregroundStyle(AppTheme.cinemaArtworkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        @ContentBuilder
        private var actions: some View {
            VStack(spacing: 12) {
                Button {
                    router.route(to: .connectToServer)
                } label: {
                    Label(L10n.couchfinConnectLibrary, systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: AppTheme.cinemaRadius))
                .tint(AppTheme.cinemaArtworkAccent)
                .foregroundStyle(.black)

                #if !os(tvOS)
                Button {
                    router.route(to: .onThisDevice)
                } label: {
                    HStack {
                        Label(L10n.onThisDevice, systemImage: "play.rectangle.on.rectangle")
                            .font(.headline)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.right")
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 12)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.couchfinLocalDescription)
                #endif
            }
        }

        @ContentBuilder
        private func artwork(size: CGSize) -> some View {
            Image(.couchfinCinema)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.3), location: 0),
                            .init(color: .clear, location: 0.2),
                            .init(color: .black.opacity(0.15), location: 0.4),
                            .init(color: .black.opacity(0.9), location: 0.65),
                            .init(color: .black, location: 0.85),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .ignoresSafeArea(.container)
                .accessibilityHidden(true)
        }
    }
}

#Preview("Welcome") {
    SelectUserView.ConnectToJellyfinView()
}

#Preview("Welcome dark") {
    SelectUserView.ConnectToJellyfinView()
        .preferredColorScheme(.dark)
}

#Preview("Welcome accessibility") {
    SelectUserView.ConnectToJellyfinView()
        .dynamicTypeSize(.accessibility3)
}
