//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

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
