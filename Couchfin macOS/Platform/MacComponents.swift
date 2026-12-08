//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import CollectionHStack
import CollectionVGrid
import Defaults
import FactoryKit
import SVGKit
import SwiftUI

// Mac versions of shared components whose shared implementations are UIKit views.
// The shared files are excluded on Mac (Tools/Couchfin/MacExclusions.txt); names and
// initializers match so shared call sites compile unchanged.

// MARK: - BlurView (Shared/Components/BlurView.swift)

enum UIBlurEffect {

    enum Style {

        case regular
        case prominent
        case light
        case dark
        case systemThinMaterial
        case systemMaterial
        case systemThickMaterial
        case systemUltraThinMaterial
    }
}

struct BlurView: NSViewRepresentable {

    let style: UIBlurEffect.Style

    init(style: UIBlurEffect.Style = .regular) {
        self.style = style
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .withinWindow
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }

    private var material: NSVisualEffectView.Material {
        switch style {
        case .systemUltraThinMaterial, .light: .hudWindow
        case .systemThickMaterial, .prominent: .sidebar
        default: .underWindowBackground
        }
    }
}

// MARK: - EmptyHitTestView (Shared/Components/EmptyHitTestView.swift)

/// An empty view for hit testing
struct EmptyHitTestView: NSViewRepresentable {

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - FastSVGView (Shared/Components/FastSVGView.swift)

struct FastSVGView: View {

    let data: Data

    @ContentBuilder
    var body: some View {
        if let image = SVGKImage(data: data)?.nsImage {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
    }
}

// MARK: - ScrollViewOffsetModifier (Shared/Extensions/ViewExtensions/Modifiers/ScrollViewOffsetModifier.swift)

struct ScrollViewOffsetModifier: ViewModifier {

    let scrollViewOffset: Binding<CGFloat>

    @ContentBuilder
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y
        } action: { _, offset in
            scrollViewOffset.wrappedValue = offset
        }
    }
}

// MARK: - ThemePreferencesModifier (Shared/Extensions/ViewExtensions/Modifiers/ThemePreferencesModifier.swift)

/// Same theme rules as iPhone. The appearance applies to the whole app (`NSApp.appearance`).
struct ThemePreferencesModifier: ViewModifier {

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .modifier(StoredThemePreferencesModifier(userID: userSessionManager.currentSession?.user.id))
    }
}

private struct StoredThemePreferencesModifier: ViewModifier {

    @Default(.appAppearance)
    private var appAppearance
    @Default(.selectUserUseSplashscreen)
    private var useSplashscreen
    @Default
    private var userAppearance: AppAppearance
    @Default
    private var userAccentColor: Color

    let userID: String?

    init(userID: String?) {
        self.userID = userID
        _userAppearance = Default(.userAppearance(userID: userID ?? "default"))
        _userAccentColor = Default(.userAccentColor(userID: userID ?? "default"))
    }

    private var theme: AppTheme.Value {
        if userID != nil {
            AppTheme.Value(appearance: userAppearance, accentColor: userAccentColor)
        } else {
            AppTheme.Value(appearance: useSplashscreen ? .dark : appAppearance)
        }
    }

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .environment(\.theme, theme)
            .tint(theme.accentColor)
            .onChange(of: theme.appearance, initial: true) { _, appearance in
                switch appearance {
                case .system: NSApp.appearance = nil
                case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
                case .light: NSApp.appearance = NSAppearance(named: .aqua)
                }
            }
    }
}

// MARK: - HourMinutePicker (Shared/Components/HourMinutePicker.swift)

struct HourMinutePicker: View {

    let title: String
    let interval: Binding<TimeInterval>

    var maximumHours: Int = 24
    var noneStyle: NoneStyle?

    private var hours: Binding<Int> {
        Binding {
            Int(interval.wrappedValue) / 3600
        } set: { newValue in
            interval.wrappedValue = TimeInterval(newValue * 3600 + minutes.wrappedValue * 60)
        }
    }

    private var minutes: Binding<Int> {
        Binding {
            (Int(interval.wrappedValue) % 3600) / 60
        } set: { newValue in
            interval.wrappedValue = TimeInterval(hours.wrappedValue * 3600 + newValue * 60)
        }
    }

    @ContentBuilder
    var body: some View {
        LabeledContent(title) {
            HStack {
                Picker(title, selection: hours) {
                    ForEach(0 ..< maximumHours, id: \.self) {
                        Text(Duration.seconds($0 * 3600), format: .units(allowed: [.hours], width: .abbreviated)).tag($0)
                    }
                }
                Picker(title, selection: minutes) {
                    ForEach(0 ..< 60, id: \.self) {
                        Text(Duration.seconds($0 * 60), format: .units(allowed: [.minutes], width: .abbreviated)).tag($0)
                    }
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}

// MARK: - iOS-only modifiers used by shared views (no effect on Mac)

extension ContentShapeKinds {

    static var contextMenuPreview: ContentShapeKinds {
        .interaction
    }
}

struct HoverEffect {

    static let automatic = HoverEffect()
    static let highlight = HoverEffect()
    static let lift = HoverEffect()
}

extension View {

    @ContentBuilder
    func hoverEffect(_ effect: HoverEffect) -> some View {
        self
    }
}

extension CollectionHStack {

    func contentInsetAdjustmentBehavior(_ behavior: UIScrollView.ContentInsetAdjustmentBehavior) -> Self {
        self
    }
}

// MARK: - Live TV guide (Shared/Views/EPGView, UIKit grid; not on Mac v1)

struct EPGView: View {

    @ContentBuilder
    var body: some View {
        ContentUnavailableView(
            L10n.guide,
            systemImage: "tv",
            description: Text(L10n.liveTVGuideUnavailableMac)
        )
    }
}

// MARK: - Logs (PulseUI has no ConsoleView on macOS)

struct ConsoleView: View {

    @ContentBuilder
    var body: some View {
        ContentUnavailableView(
            L10n.logs,
            systemImage: "doc.text.magnifyingglass",
            description: Text(L10n.logViewerUnavailableMac)
        )
    }
}

extension CollectionVGrid {

    func contentInsetAdjustmentBehavior(_ behavior: UIScrollView.ContentInsetAdjustmentBehavior) -> Self {
        self
    }
}

// MARK: - SplitLoginWindowView (Couchfin tvOS/Components/SplitLoginWindowView.swift)

/// Connect and sign-in screens take their non-iOS layout on Mac: two grouped forms side by side.
struct SplitLoginWindowView<Leading: View, Trailing: View>: View {

    private let isLoading: Bool
    private let leadingContentView: Leading
    private let trailingContentView: Trailing
    private let backgroundImageSource: ImageSource?

    init(
        isLoading: Bool = false,
        backgroundImageSource: ImageSource? = nil,
        @ContentBuilder leadingContentView: @escaping () -> Leading,
        @ContentBuilder trailingContentView: @escaping () -> Trailing
    ) {
        self.backgroundImageSource = backgroundImageSource
        self.isLoading = isLoading
        self.leadingContentView = leadingContentView()
        self.trailingContentView = trailingContentView()
    }

    @ContentBuilder
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form {
                leadingContentView
            }
            .formStyle(.grouped)

            Divider()

            Form {
                trailingContentView
            }
            .formStyle(.grouped)
        }
        .scrollContentBackground(backgroundImageSource == nil ? .automatic : .hidden)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Image(.couchfinLogo)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 22)
            }
            ToolbarItem(placement: .primaryAction) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .background {
            if let backgroundImageSource {
                ZStack {
                    ImageView(backgroundImageSource)
                        .aspectRatio(contentMode: .fill)
                        .id(backgroundImageSource)

                    Color.black
                        .opacity(0.85)
                }
                .ignoresSafeArea()
            }
        }
    }
}
