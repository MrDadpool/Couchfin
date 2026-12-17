//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct NavigationBarCloseButtonModifier: ViewModifier {

    let disabled: Bool
    let action: () -> Void

    @ContentBuilder
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                // Couchfin: iOS 27 deployment target, so only the system close button is needed.
                Button(role: .close, action: action)
                    .disabled(disabled)
            }
        }
    }
}
