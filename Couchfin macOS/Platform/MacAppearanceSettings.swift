//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import SwiftUI

/// Presets write the existing preferences, so custom colors and older saved choices still work.
enum MacThemePreset: String, CaseIterable, Identifiable {

    case system
    case cinema
    case daylight
    case graphite
    case ocean
    case forest
    case rose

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
        }
    }

    var appearance: AppAppearance {
        switch self {
        case .system: .system
        case .daylight, .rose: .light
        default: .dark
        }
    }

    var accent: Color {
        switch self {
        case .system: Color(nsColor: .controlAccentColor)
        case .cinema: AppTheme.cinemaAccent
        case .daylight: .blue
        case .graphite: .gray
        case .ocean: .teal
        case .forest: .green
        case .rose: .pink
        }
    }
}

struct MacAppearanceSettings: View {

    @Environment(\.colorScheme)
    private var colorScheme

    @Binding
    var appearance: AppAppearance
    @Binding
    var accentColor: Color

    @ContentBuilder
    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                ForEach(MacThemePreset.allCases) { preset in
                    presetButton(preset)
                }
            }
            .padding(.vertical, 8)

            Picker(L10n.appearance, selection: $appearance)
            ColorPicker(L10n.accentColor, selection: $accentColor, supportsOpacity: false)
        } header: {
            Text(L10n.theme)
        } footer: {
            Text(L10n.themeDescription)
        }
    }

    private func presetButton(_ preset: MacThemePreset) -> some View {
        let selected = appearance == preset.appearance && NSColor(accentColor).isEqual(NSColor(preset.accent))
        return Button {
            appearance = preset.appearance
            accentColor = preset.accent
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.secondary.opacity(0.15))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preset.accent)
                            .frame(width: 36, height: 6)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.primary.opacity(0.18))
                            .frame(height: 5)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.primary.opacity(0.1))
                            .frame(height: 5)
                    }
                }
                .padding(10)
                .frame(height: 64)
                .background(AppTheme.cinemaBackground, in: RoundedRectangle(cornerRadius: 6))
                .environment(\.colorScheme, preset.appearance == .system ? colorScheme : (preset.appearance == .light ? .light : .dark))
                .accessibilityHidden(true)

                HStack {
                    Text(preset.title)
                    Spacer(minLength: 4)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .accessibilityHidden(true)
                }
                .font(.callout)
            }
            .padding(8)
            .background(.quaternary.opacity(selected ? 1 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MacSettingsWindow: View {

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @ContentBuilder
    var body: some View {
        NavigationInjectionView(coordinator: .init()) {
            if userSessionManager.currentSession != nil {
                SettingsView()
            } else {
                AppSettingsView()
            }
        }
        .id(userSessionManager.currentSession?.user.id)
        .modifier(ThemePreferencesModifier())
        .frame(minWidth: 560, idealWidth: 680, minHeight: 480, idealHeight: 680)
    }
}
