//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
@testable import Couchfin
import SwiftUI
import Testing

/// Couchfin: the AppKit stand-ins that let shared UIKit-flavored code build on macOS.
struct AppKitCompatibilityTests {

    @Test
    func `image survives PNG round trip`() throws {
        let context = try #require(CGContext(
            data: nil,
            width: 4,
            height: 2,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        let cgImage = try #require(context.makeImage())

        let image = UIImage(cgImage: cgImage)
        let data = try #require(image.pngData())
        let decoded = try #require(UIImage(data: data)?.cgImage)

        #expect(decoded.width == 4)
        #expect(decoded.height == 2)
    }

    /// AppKit's `getRed` raises for gray and SwiftUI-backed colors; `overlayColor` must not.
    @Test(arguments: [NSColor.black, NSColor.white, NSColor(Color.orange), NSColor.controlAccentColor])
    func `overlay color handles any color space`(color: NSColor) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        #expect(color.getSRGBComponents(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect([NSColor.white, NSColor.black].contains(color.overlayColor))
    }

    @Test
    func `overlay color contrasts`() {
        #expect(NSColor.black.overlayColor == .white)
        #expect(NSColor.white.overlayColor == .black)
    }

    @Test
    func `collation has letter index`() {
        let titles = UILocalizedIndexedCollation.current().sectionTitles

        #expect(titles.count == 27)
        #expect(titles.first == "A")
        #expect(titles.last == "#")
    }
}
