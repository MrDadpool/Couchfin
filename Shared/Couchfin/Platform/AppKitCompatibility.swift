//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(macOS)
import AppKit
import SwiftUI

// Couchfin: lets Shared code written against UIKit names build in the macOS app.
//
// Only the image, color and font types are mapped, because their AppKit twins cover the same jobs.
// Anything with different behavior (views, gestures, devices) is excluded from the Mac target or
// gets its own macOS branch instead. Keeping these names means upstream files need almost no edits.

typealias UIImage = NSImage
typealias UIColor = NSColor
typealias UIFont = NSFont
typealias UIWindow = NSWindow

extension Color {

    init(uiColor: NSColor) {
        self.init(nsColor: uiColor)
    }
}

extension NSColor {

    static var systemBackground: NSColor {
        .windowBackgroundColor
    }

    static var secondarySystemBackground: NSColor {
        .controlBackgroundColor
    }

    static var tertiarySystemBackground: NSColor {
        .underPageBackgroundColor
    }
}

extension NSImage {

    var cgImage: CGImage? {
        cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: .zero)
    }

    func pngData() -> Data? {
        guard let cgImage else { return nil }

        return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    }

    func jpegData(compressionQuality: CGFloat) -> Data? {
        guard let cgImage else { return nil }

        return NSBitmapImageRep(cgImage: cgImage)
            .representation(using: .jpeg, properties: [.compressionFactor: compressionQuality])
    }

    /// Image decoding happens lazily on macOS; returning `self` keeps call sites shared with iOS.
    func byPreparingForDisplay() async -> NSImage? {
        self
    }
}

typealias UIContentSizeCategory = ContentSizeCategory

/// Stand-in for UIKit's blur styles, mapped to AppKit materials in `BlurView`.
enum UIBlurEffect {

    enum Style {

        case regular
        case prominent
        case dark
        case light
        case systemMaterial
        case systemThinMaterial
        case systemUltraThinMaterial
        case systemThickMaterial
        case systemChromeMaterial

        var material: NSVisualEffectView.Material {
            switch self {
            case .dark, .systemThickMaterial, .systemChromeMaterial: .hudWindow
            case .systemThinMaterial, .systemUltraThinMaterial: .popover
            default: .underWindowBackground
            }
        }
    }
}

/// Stand-in for `UIDevice`, with the members Shared code reads.
final class UIDevice {

    static let current = UIDevice()

    enum Idiom {

        case unspecified
        case phone
        case pad
        case tv
        case mac
    }

    let userInterfaceIdiom: Idiom = .mac
    let systemName = "macOS"
    let model = "Mac"

    var name: String {
        Host.current().localizedName ?? "Mac"
    }

    var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// macOS has no vendor identifier; Couchfin keeps its own stable ID (`CouchfinIdentity.deviceID`).
    var identifierForVendor: UUID? {
        nil
    }
}

/// Stand-in for `UIApplication`: opening URLs and app lifecycle notifications.
@MainActor
final class UIApplication {

    static let shared = UIApplication()

    /// Opens System Settings.
    nonisolated static let openSettingsURLString = "x-apple.systempreferences:"

    nonisolated static let didBecomeActiveNotification = NSApplication.didBecomeActiveNotification
    nonisolated static let didEnterBackgroundNotification = NSApplication.didHideNotification
    nonisolated static let willEnterForegroundNotification = NSApplication.willUnhideNotification
    nonisolated static let willResignActiveNotification = NSApplication.willResignActiveNotification
    nonisolated static let willTerminateNotification = NSApplication.willTerminateNotification

    @discardableResult
    func open(_ url: URL) async -> Bool {
        NSWorkspace.shared.open(url)
    }

    func open(_ url: URL, completionHandler: ((Bool) -> Void)? = nil) {
        let success = NSWorkspace.shared.open(url)
        completionHandler?(success)
    }
}

extension Image {

    init(uiImage: NSImage) {
        self.init(nsImage: uiImage)
    }
}

extension NSImage {

    /// macOS version of the iOS tile cropper in UIImage.swift (trickplay previews).
    func getTileImage(index: Int, columns: Int, tileSize: CGSize) -> NSImage? {
        guard index >= 0, columns > 0, let cgImage else { return nil }

        let rect = CGRect(
            x: CGFloat(index % columns) * tileSize.width,
            y: CGFloat(index / columns) * tileSize.height,
            width: tileSize.width,
            height: tileSize.height
        )

        guard !rect.isEmpty,
              CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height).contains(rect),
              let tile = cgImage.cropping(to: rect)
        else { return nil }

        return NSImage(cgImage: tile, size: NSSize(width: tile.width, height: tile.height))
    }
}

/// Stand-in for `UIScene` lifecycle notifications: a Mac app "goes to the background" when hidden.
enum UIScene {

    static let didEnterBackgroundNotification = NSApplication.didHideNotification
    static let willEnterForegroundNotification = NSApplication.willUnhideNotification
}

// MARK: - iOS-only SwiftUI modifiers

// No-op or nearest macOS equivalents, so shared views compile unchanged. Swift prefers these available
// declarations over the SDK's macOS-unavailable ones.

extension PrimitiveButtonStyle where Self == PlainButtonStyle {

    static var card: PlainButtonStyle {
        .plain
    }
}

struct HoverEffect {

    static let automatic = HoverEffect()
    static let highlight = HoverEffect()
    static let lift = HoverEffect()
}

extension View {

    @ContentBuilder
    func hoverEffect(_ effect: HoverEffect = .automatic, isEnabled: Bool = true) -> some View {
        self
    }
}

extension ContentShapeKinds {

    static var contextMenuPreview: ContentShapeKinds {
        .interaction
    }
}

extension ToolbarPlacement {

    static var navigationBar: ToolbarPlacement {
        .windowToolbar
    }
}

// MARK: - Traits and dynamic colors

enum UIUserInterfaceStyle {

    case unspecified
    case light
    case dark
}

/// Stand-in for the trait values Shared code reads.
struct UITraitCollection {

    var userInterfaceStyle: UIUserInterfaceStyle

    @MainActor
    static var current: UITraitCollection {
        UITraitCollection(appearance: NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)!)
    }

    init(userInterfaceStyle: UIUserInterfaceStyle) {
        self.userInterfaceStyle = userInterfaceStyle
    }

    init(appearance: NSAppearance) {
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        self.userInterfaceStyle = isDark ? .dark : .light
    }

    @MainActor
    var displayScale: CGFloat {
        NSScreen.main?.backingScaleFactor ?? 2
    }

    var appearance: NSAppearance? {
        NSAppearance(named: userInterfaceStyle == .dark ? .darkAqua : .aqua)
    }
}

extension NSColor {

    /// Matches `UIColor(dynamicProvider:)`: resolved again whenever the appearance changes.
    convenience init(dynamicProvider: @escaping (UITraitCollection) -> NSColor) {
        self.init(name: nil) { appearance in
            dynamicProvider(UITraitCollection(appearance: appearance))
        }
    }

    func resolvedColor(with traits: UITraitCollection) -> NSColor {
        var resolved = self
        traits.appearance?.performAsCurrentDrawingAppearance {
            resolved = self.usingColorSpace(.sRGB) ?? self
        }
        return resolved
    }
}

// MARK: - Collation

/// Stand-in for `UILocalizedIndexedCollation`: the letter index for library jump bars.
final class UILocalizedIndexedCollation {

    static func current() -> UILocalizedIndexedCollation {
        UILocalizedIndexedCollation()
    }

    let sectionTitles: [String] = (65 ... 90).compactMap { UnicodeScalar($0).map(String.init) } + ["#"]
}

// MARK: - Accessibility

enum UIAccessibility {

    enum Notification {

        case announcement
    }

    @MainActor
    static func post(notification: Notification, argument: Any?) {
        guard let text = argument as? String, let app = NSApp else { return }

        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }
}

// MARK: - Editing and keyboards

enum EditMode {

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

enum UIKeyboardType {

    case `default`
    case asciiCapable
    case numberPad
    case decimalPad
    case URL
    case emailAddress
}

extension View {

    @ContentBuilder
    func keyboardType(_ type: UIKeyboardType) -> some View {
        self
    }
}

/// macOS text fields don't autocapitalize, so the modifier has nothing to change.
struct TextInputAutocapitalization {

    static let never = Self()
    static let words = Self()
    static let sentences = Self()
    static let characters = Self()
}

extension View {

    @ContentBuilder
    func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> some View {
        self
    }
}

extension NSColor {

    /// Stand-in for UIKit's `getRed(_:green:blue:alpha:)`. AppKit's version raises for colors outside an RGB
    /// color space (gray, catalog and SwiftUI-backed colors), so this converts through Core Graphics instead.
    @discardableResult
    nonisolated func getSRGBComponents(
        _ red: inout CGFloat,
        green: inout CGFloat,
        blue: inout CGFloat,
        alpha: inout CGFloat
    ) -> Bool {
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let components = cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components,
              components.count == 4
        else { return false }

        red = components[0]
        green = components[1]
        blue = components[2]
        alpha = components[3]
        return true
    }
}

@MainActor
extension ImageRenderer {

    var uiImage: NSImage? {
        nsImage
    }
}
#endif
