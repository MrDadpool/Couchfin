//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit

/// Mac version of `Shared/Extensions/UIImage.swift` (excluded on Mac: it uses UIKit-only image APIs).
extension NSImage {

    private var bitmap: NSBitmapImageRep? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

        return NSBitmapImageRep(cgImage: cgImage)
    }

    func data(maxSize: Int? = 30_000_000) throws -> (data: Data, contentType: String) {
        guard let bitmap else { throw ErrorMessage(L10n.unknownError) }

        func validate(_ data: Data) throws {
            guard let maxSize else { return }

            if data.count > maxSize {
                throw ErrorMessage(
                    "Image is too large (\(data.count.formatted(.byteCount(style: .file))) / \(maxSize.formatted(.byteCount(style: .file)))"
                )
            }
        }

        if bitmap.hasAlpha, let pngData = bitmap.representation(using: .png, properties: [:]) {
            try validate(pngData)
            return (pngData, "image/png")
        } else if let jpgData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 1.0]) {
            try validate(jpgData)
            return (jpgData, "image/jpeg")
        } else {
            throw ErrorMessage(L10n.unknownError)
        }
    }

    /// Crops tile `index` from a sheet of `tileSize`-pixel tiles laid out `columns` per row.
    func getTileImage(index: Int, columns: Int, tileSize: CGSize) -> NSImage? {
        guard index >= 0, columns > 0, let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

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

extension NSImage {

    /// UIKit `pngData()`.
    func pngData() -> Data? {
        bitmap?.representation(using: .png, properties: [:])
    }
}

extension NSImage {

    /// UIKit `byPreparingForDisplay()`; AppKit decodes on draw.
    func byPreparingForDisplay() async -> NSImage? {
        self
    }
}
