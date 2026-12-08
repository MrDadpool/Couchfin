//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Mac counterparts of `Swiftfin/Extensions/View/View-iOS.swift` (excluded on Mac: it imports Mantis).
extension View {

    // TODO: (Mac M1): filter menu in the toolbar. The iOS drawer is UIKit-based.
    @ContentBuilder
    func navigationBarFilterDrawer(
        viewModel: FilterViewModel,
        types: [ItemFilterType]
    ) -> some View {
        self
    }

    @ContentBuilder
    func navigationBarCloseButton(
        disabled: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        modifier(
            NavigationBarCloseButtonModifier(
                disabled: disabled,
                action: action
            )
        )
    }

    @ContentBuilder
    func navigationBarMenuButton(
        isLoading: Bool = false,
        isHidden: Bool = false,
        @ContentBuilder
        _ items: @escaping () -> some View
    ) -> some View {
        modifier(
            NavigationBarMenuButtonModifier(
                isLoading: isLoading,
                isHidden: isHidden,
                menuContent: items
            )
        )
    }

    /// - Important: This does nothing on macOS.
    @ContentBuilder
    func listRowCornerRadius(_ radius: CGFloat) -> some View {
        self
    }

    /// Photo upload with cropping is iPhone and iPad only (Mantis). Does nothing on macOS.
    @ContentBuilder
    func photoPicker(
        isPresented: Binding<Bool>,
        isSaving: Bool,
        cropShape: PhotoCropShape = .rect,
        presetRatio: PhotoCropPresetRatio = .canUseMultiplePresetFixedRatio(defaultRatio: 0),
        onSave: @escaping (UIImage) -> Void
    ) -> some View {
        self
    }
}

/// Stand-ins for the Mantis option types the shared call sites pass.
enum PhotoCropShape {

    case rect
    case square
    case circle(maskOnly: Bool = false)
}

enum PhotoCropPresetRatio {

    case canUseMultiplePresetFixedRatio(defaultRatio: Double = 0)
    case alwaysUsingOnePresetFixedRatio(ratio: Double = 0)
}
