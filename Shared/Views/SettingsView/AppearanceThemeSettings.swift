//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Presets write the existing preferences, so custom colors and older saved choices still work.
enum AppThemePreset: String, CaseIterable, Identifiable {

    case system
    case cinema
    case daylight
    case graphite
    case ocean
    case forest
    case rose
    case kids

    var id: String {
        rawValue
    }

    var title: LocalizedStringResource {
        switch self {
        case .system: "System"
        case .cinema: "Cinema"
        case .daylight: "Daylight"
        case .graphite: "Graphite"
        case .ocean: "Ocean"
        case .forest: "Forest"
        case .rose: "Rose"
        case .kids: "Kids"
        }
    }

    var appearance: AppAppearance {
        switch self {
        case .system: .system
        case .daylight, .rose, .kids: .light
        default: .dark
        }
    }

    var accent: Color {
        switch self {
        case .system: Color.accentColor
        case .cinema: AppTheme.cinemaAccent
        case .daylight: .blue
        case .graphite: .gray
        case .ocean: .teal
        case .forest: .green
        case .rose: .pink
        case .kids: Color(red: 0.1, green: 0.58, blue: 0.48)
        }
    }
}

struct AppearanceThemeSettings: View {

    @Environment(\.self)
    private var environment

    @Binding
    var appearance: AppAppearance
    @Binding
    var accentColor: Color

    /// The preset matching the current appearance and accent, or `nil` for a custom mix.
    private var currentPreset: AppThemePreset? {
        AppThemePreset.allCases.first { appearance == $0.appearance && isSameColor(accentColor, $0.accent) }
    }

    /// A saved accent comes back as a plain color, never equal to the preset's adaptive one; compare what
    /// they draw on screen instead.
    private func isSameColor(_ lhs: Color, _ rhs: Color) -> Bool {
        let a = lhs.resolve(in: environment)
        let b = rhs.resolve(in: environment)

        return abs(a.red - b.red) < 0.01 && abs(a.green - b.green) < 0.01 && abs(a.blue - b.blue) < 0.01
    }

    /// Couchfin: a compact menu instead of a grid of preview cards, which took most of the screen.
    private var presetSelection: Binding<AppThemePreset?> {
        Binding {
            currentPreset
        } set: { preset in
            guard let preset else { return }

            appearance = preset.appearance
            accentColor = preset.accent
        }
    }

    @ContentBuilder
    var body: some View {
        Section {
            Picker(selection: presetSelection) {
                ForEach(AppThemePreset.allCases) { preset in
                    Text(preset.title)
                        .tag(AppThemePreset?.some(preset))
                }

                if currentPreset == nil {
                    Text(L10n.custom)
                        .tag(AppThemePreset?.none)
                }
            } label: {
                Text(L10n.preset)
            }

            Picker(L10n.appearance, selection: $appearance)
            ColorPicker(L10n.accentColor, selection: $accentColor, supportsOpacity: false)
        } header: {
            Text(L10n.theme)
        } footer: {
            Text(L10n.themeDescription)
        }
    }
}
