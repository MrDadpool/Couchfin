//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

@propertyWrapper
struct AppTheme: DynamicProperty {

    struct Value: Equatable {

        var appearance: AppAppearance = .dark
        var accentColor: Color = AppTheme.cinemaAccent

        func resolved(colorScheme: ColorScheme, contrast: ColorSchemeContrast) -> Value {
            Value(
                appearance: appearance,
                accentColor: contrast == .increased ? accentColor.mix(
                    with: colorScheme == .dark ? .white : .black,
                    by: 0.25
                ) : accentColor
            )
        }
    }

    @Environment(\.colorScheme)
    private var colorScheme
    @Environment(\EnvironmentValues.colorSchemeContrast as WritableKeyPath<EnvironmentValues, ColorSchemeContrast>)
    private var contrast
    @Environment(\.theme)
    private var theme

    var wrappedValue: Value {
        theme.resolved(colorScheme: colorScheme, contrast: contrast)
    }
}

/// Couchfin cinema: artwork carries the screen; amber identifies actions.
extension AppTheme {

    static let cinemaAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.765, blue: 0.416, alpha: 1)
            : UIColor(red: 0.55, green: 0.29, blue: 0.02, alpha: 1)
    })
    #if os(tvOS)
    static let cinemaBackground = Color(red: 0.055, green: 0.059, blue: 0.067)
    static let cinemaSurface = Color(red: 0.09, green: 0.095, blue: 0.105)
    #else
    static let cinemaBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.059, blue: 0.067, alpha: 1)
            : .systemBackground
    })
    static let cinemaSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.095, blue: 0.105, alpha: 1)
            : .secondarySystemBackground
    })
    #endif
    static let cinemaArtworkBackground = Color.black
    static let cinemaArtworkAccent = Color(red: 1, green: 0.765, blue: 0.416)
    static let cinemaArtworkSecondary = Color.white.opacity(0.78)
    static let cinemaTitle = Font.system(.largeTitle, design: .default).weight(.heavy)
    static let cinemaSectionTitle = Font.title2.weight(.bold)
    static let cinemaSpacing: CGFloat = 24
    static let cinemaSectionSpacing: CGFloat = 32
    static let cinemaRadius: CGFloat = 20
    static let cinemaReadableWidth: CGFloat = 560
}
