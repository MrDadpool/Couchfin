//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

#if os(macOS)
// Couchfin: AppKit version. `UIBlurEffect.Style` is mapped in AppKitCompatibility.swift.
struct BlurView: NSViewRepresentable {

    let style: UIBlurEffect.Style

    init(style: UIBlurEffect.Style = .regular) {
        self.style = style
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .withinWindow
        view.state = .active
        view.material = style.material
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = style.material
    }
}
#else
struct BlurView: PlatformViewRepresentable {

    let style: UIBlurEffect.Style

    init(style: UIBlurEffect.Style = .regular) {
        self.style = style
    }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: style))
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}
#endif
