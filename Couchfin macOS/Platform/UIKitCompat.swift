//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import SwiftUI

// Couchfin macOS: the Mac target compiles the shared upstream code unchanged where it can.
// These stand in for the UIKit names that shared code uses for simple values (colors, images,
// device facts, traits, opening URLs), so shared files need no per-platform edits and upstream
// rebases stay clean. Anything with real UIKit behavior (views, gestures, view controllers) is
// excluded from the Mac target instead (Tools/Couchfin/MacExclusions.txt).

typealias UIImage = NSImage
typealias UIColor = NSColor
typealias UIFont = NSFont
typealias UIEdgeInsets = NSEdgeInsets

// MARK: - Device

enum UIUserInterfaceIdiom {

    case unspecified
    case phone
    case pad
    case tv
    case carPlay
    case mac
    case vision
}

enum UIUserInterfaceStyle {

    case unspecified
    case light
    case dark
}

final class UIDevice: @unchecked Sendable {

    static let current = UIDevice()

    let userInterfaceIdiom: UIUserInterfaceIdiom = .mac
    let model = "Mac"
    let systemName = "macOS"

    var name: String {
        Host.current().localizedName ?? "Mac"
    }

    var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// Stable per install, like iOS `identifierForVendor`.
    var identifierForVendor: UUID? {
        let key = "couchfin.mac.identifierForVendor"
        if let stored = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: stored) {
            return id
        }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }
}

/// Haptics do nothing on Mac; the shared `UIDevice.feedback` / `impact` helpers only call them on iOS.
enum UINotificationFeedbackGenerator {

    enum FeedbackType {

        case success
        case warning
        case error
    }
}

final class UIImpactFeedbackGenerator {

    enum FeedbackStyle {

        case light
        case medium
        case heavy
        case soft
        case rigid
    }

    init(style: FeedbackStyle) {}

    func prepare() {}
    func impactOccurred() {}
    func impactOccurred(intensity: CGFloat) {}
}

// MARK: - Traits

enum UIContentSizeCategory: Equatable {

    case unspecified
    case extraSmall
    case small
    case medium
    case large
    case extraLarge
    case extraExtraLarge
    case extraExtraExtraLarge
    case accessibilityMedium
    case accessibilityLarge
    case accessibilityExtraLarge
    case accessibilityExtraExtraLarge
    case accessibilityExtraExtraExtraLarge

    var isAccessibilityCategory: Bool {
        switch self {
        case .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
             .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge:
            true
        default:
            false
        }
    }
}

final class UITraitCollection {

    let userInterfaceStyle: UIUserInterfaceStyle
    let horizontalSizeClass: UserInterfaceSizeClass = .regular
    let preferredContentSizeCategory: UIContentSizeCategory = .large

    init(userInterfaceStyle: UIUserInterfaceStyle) {
        self.userInterfaceStyle = userInterfaceStyle
    }

    convenience init(appearance: NSAppearance) {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        self.init(userInterfaceStyle: isDark ? .dark : .light)
    }

    static var current: UITraitCollection {
        UITraitCollection(appearance: NSAppearance.currentDrawing())
    }

    var displayScale: CGFloat {
        NSScreen.main?.backingScaleFactor ?? 2
    }
}

// MARK: - Colors and images

extension NSColor {

    /// UIKit-style dynamic color, resolved against the current appearance.
    convenience init(dynamicProvider: @escaping (UITraitCollection) -> NSColor) {
        self.init(name: nil) { appearance in
            dynamicProvider(UITraitCollection(appearance: appearance))
        }
    }

    static var systemBackground: NSColor {
        .windowBackgroundColor
    }

    static var secondarySystemBackground: NSColor {
        .controlBackgroundColor
    }

    static var tertiarySystemBackground: NSColor {
        .underPageBackgroundColor
    }

    static var systemFill: NSColor {
        .quaternaryLabelColor
    }

    static var secondarySystemFill: NSColor {
        .quaternaryLabelColor
    }

    static var tertiarySystemFill: NSColor {
        .quaternaryLabelColor
    }

    static var label: NSColor {
        .labelColor
    }

    static var secondaryLabel: NSColor {
        .secondaryLabelColor
    }
}

extension NSColor {

    /// UIKit `resolvedColor(with:)`: the color as it looks in that appearance, in sRGB so components can be read.
    func resolvedColor(with traits: UITraitCollection) -> NSColor {
        let appearance = NSAppearance(named: traits.userInterfaceStyle == .dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()
        var resolved = self
        appearance.performAsCurrentDrawingAppearance {
            resolved = self.usingColorSpace(.sRGB) ?? self
        }
        return resolved
    }

    /// UIKit `getRed` returns whether the color could be converted; AppKit's raises for non-RGB colors.
    @discardableResult
    func getRed(_ red: inout CGFloat, green: inout CGFloat, blue: inout CGFloat, alpha: inout CGFloat) -> Bool {
        guard let rgb = usingColorSpace(.sRGB) else { return false }

        red = rgb.redComponent
        green = rgb.greenComponent
        blue = rgb.blueComponent
        alpha = rgb.alphaComponent
        return true
    }
}

extension Color {

    init(uiColor: NSColor) {
        self.init(nsColor: uiColor)
    }
}

extension Image {

    init(uiImage: NSImage) {
        self.init(nsImage: uiImage)
    }
}

@MainActor
extension ImageRenderer {

    var uiImage: NSImage? {
        nsImage
    }
}

// MARK: - Accessibility

enum UIAccessibility {

    enum Notification {

        case announcement
        case screenChanged
        case layoutChanged
    }

    static func post(notification: Notification, argument: Any?) {
        guard notification == .announcement, let text = argument as? String else { return }

        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    static var isVoiceOverRunning: Bool {
        NSWorkspace.shared.isVoiceOverEnabled
    }

    static var isSwitchControlRunning: Bool {
        NSWorkspace.shared.isSwitchControlEnabled
    }

    static var isDarkerSystemColorsEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    static let darkerSystemColorsStatusDidChangeNotification = NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
}

// MARK: - Opening URLs

@MainActor
final class UIApplication {

    static let shared = UIApplication()

    /// Unlike iOS, NSWorkspace will open files and launch apps. URLs can come from the
    /// server (trailers, socket commands), so only web pages and System Settings open.
    private static let openableSchemes: Set<String> = ["http", "https", "x-apple.systempreferences"]

    @discardableResult
    func open(_ url: URL) async -> Bool {
        guard let scheme = url.scheme?.lowercased(), Self.openableSchemes.contains(scheme) else { return false }

        return NSWorkspace.shared.open(url)
    }

    func open(_ url: URL, options: [AnyHashable: Any] = [:], completionHandler: ((Bool) -> Void)? = nil) {
        Task { @MainActor in
            let opened = await open(url)
            completionHandler?(opened)
        }
    }

    static var appVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    static var bundleVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    #if DEBUG
    static var gitBranch: String? {
        nil
    }
    #endif

    /// No alternate icons on Mac.
    var alternateIconName: String? {
        nil
    }

    func setAlternateIconName(_ name: String?) async throws {}

    /// iOS opens the app's page in Settings; on Mac, System Settings.
    static let openSettingsURLString = "x-apple.systempreferences:"

    // App lifecycle names used by shared code (Shared/Services/Notifications.swift).
    // A Mac app is not backgrounded or suspended like an iPhone app, and video keeps playing
    // when the app is hidden or loses focus (like QuickTime), so the background names are never posted.
    nonisolated static let didBecomeActiveNotification = NSApplication.didBecomeActiveNotification
    nonisolated static let willResignActiveNotification = NSApplication.willResignActiveNotification
    nonisolated static let willTerminateNotification = NSApplication.willTerminateNotification
    nonisolated static let didEnterBackgroundNotification = Notification.Name("CouchfinMac.neverBackgrounded")
    nonisolated static let willEnterForegroundNotification = Notification.Name("CouchfinMac.neverForegrounded")
}

enum UIScene {

    nonisolated static let didEnterBackgroundNotification = UIApplication.didEnterBackgroundNotification
    nonisolated static let willEnterForegroundNotification = UIApplication.willEnterForegroundNotification
}

// MARK: - Gesture state values (shared gesture settings store these)

enum UIGestureRecognizer {

    enum State {

        case possible
        case began
        case changed
        case ended
        case cancelled
        case failed
    }
}

typealias UILongPressGestureRecognizer = UIGestureRecognizer

// MARK: - Orientation (iPhone only; kept so shared `supportedOrientations` compiles)

struct UIInterfaceOrientationMask: OptionSet, Equatable {

    let rawValue: UInt

    static let portrait = UIInterfaceOrientationMask(rawValue: 1 << 1)
    static let portraitUpsideDown = UIInterfaceOrientationMask(rawValue: 1 << 2)
    static let landscapeLeft = UIInterfaceOrientationMask(rawValue: 1 << 4)
    static let landscapeRight = UIInterfaceOrientationMask(rawValue: 1 << 3)
    static let landscape: UIInterfaceOrientationMask = [.landscapeLeft, .landscapeRight]
    static let all: UIInterfaceOrientationMask = [.portrait, .portraitUpsideDown, .landscape]
    static let allButUpsideDown: UIInterfaceOrientationMask = [.portrait, .landscape]
}

struct SupportedOrientationsPreferenceKey: PreferenceKey {

    static let defaultValue: UIInterfaceOrientationMask = .allButUpsideDown

    static func reduce(value: inout UIInterfaceOrientationMask, nextValue: () -> UIInterfaceOrientationMask) {
        value = nextValue()
    }
}

// MARK: - iOS-only SwiftUI modifiers used by shared views (no effect on Mac)

struct TextInputAutocapitalization {

    static let never = TextInputAutocapitalization()
    static let words = TextInputAutocapitalization()
    static let sentences = TextInputAutocapitalization()
    static let characters = TextInputAutocapitalization()
}

enum UIScrollView {

    enum ContentInsetAdjustmentBehavior {

        case automatic
        case scrollableAxes
        case never
        case always
    }
}

extension View {

    @ContentBuilder
    func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> some View {
        self
    }
}

struct UIRectEdge: OptionSet {

    let rawValue: UInt

    static let top = UIRectEdge(rawValue: 1 << 0)
    static let left = UIRectEdge(rawValue: 1 << 1)
    static let bottom = UIRectEdge(rawValue: 1 << 2)
    static let right = UIRectEdge(rawValue: 1 << 3)
    static let all: UIRectEdge = [.top, .left, .bottom, .right]
}

extension ToolbarItemPlacement {

    /// iOS `topBarTrailing`; the Mac toolbar's trailing actions.
    static var topBarTrailing: ToolbarItemPlacement {
        .primaryAction
    }

    /// iOS `topBarLeading`; on Mac the cancel/close position.
    static var topBarLeading: ToolbarItemPlacement {
        .cancellationAction
    }
}

typealias UIWindow = NSWindow

extension ToolbarPlacement {

    /// iOS `navigationBar`; on Mac the window toolbar.
    static var navigationBar: ToolbarPlacement {
        .windowToolbar
    }
}

/// A–Z section index titles (UIKit `UILocalizedIndexedCollation`), for the letter filter.
final class UILocalizedIndexedCollation {

    static func current() -> UILocalizedIndexedCollation {
        UILocalizedIndexedCollation()
    }

    let sectionTitles: [String] = (UnicodeScalar("A").value ... UnicodeScalar("Z").value)
        .compactMap(UnicodeScalar.init)
        .map { String($0) } + ["#"]
}

// MARK: - iOS-only SwiftUI navigation and editing names

/// iOS `EditMode` (list reordering); Mac lists are always reorderable.
enum EditMode: Hashable {

    case inactive
    case transient
    case active

    var isEditing: Bool {
        self != .inactive
    }
}

extension EnvironmentValues {

    @Entry
    var editMode: Binding<EditMode>? = nil
}

/// iOS on-screen keyboard types; Mac uses the hardware keyboard.
enum UIKeyboardType {

    case `default`
    case numberPad
    case decimalPad
    case numbersAndPunctuation
    case URL
    case emailAddress
}

extension View {

    @ContentBuilder
    func keyboardType(_ type: UIKeyboardType) -> some View {
        self
    }
}
