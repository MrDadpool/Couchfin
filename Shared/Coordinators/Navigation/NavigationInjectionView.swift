//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
import Transmission

// TODO: have full screen zoom presentation zoom from/to center
//       - probably need to make mock view with matching ids

struct PresentationControllerShouldDismissPreferenceKey: PreferenceKey {

    static let defaultValue: Bool = true

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = nextValue()
    }
}

struct NavigationInjectionView: View {

    @StateObject
    private var coordinator: NavigationCoordinator

    @State
    private var isPresentationInteractive: Bool = true

    #if os(macOS)
    @Environment(\.openWindow)
    private var openWindow
    #endif

    private let content: AnyView

    init(
        coordinator: @autoclosure @escaping () -> NavigationCoordinator,
        @ContentBuilder content: @escaping () -> some View
    ) {
        _coordinator = StateObject(wrappedValue: coordinator())
        self.content = AnyView(content())
    }

    @ContentBuilder
    var body: some View {
        NavigationStack(path: $coordinator.path) {
            content
                .trackingFrame(for: .layoutContainer)
                .navigationDestination(for: NavigationRoute.self) { route in
                    route.destination
                        .trackingFrame(for: .layoutContainer)
                        .removingViewContext(.isTabRoot)
                        .environment(
                            \.router,
                            .init(
                                navigationCoordinator: coordinator,
                                isRootOfPath: false
                            )
                        )
                }
        }
        .trackingFrame(for: .navigationStack)
        .environment(
            \.router,
            .init(
                navigationCoordinator: coordinator,
                isRootOfPath: true
            )
        )
        .environmentObject(coordinator)
        #if os(tvOS)
        .fullScreenCover(
            item: $coordinator.presentedSheet
        ) {
            coordinator.presentedSheet = nil
        } content: { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route
                    .destination
                    .removingViewContext(.isTabRoot)
            }
            .transformEnvironment(\.frameForParentView) { $0[.tabView] = nil }
            .background(.regularMaterial)
        }
        .fullScreenCover(
            item: $coordinator.presentedFullScreen
        ) { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route
                    .destination
                    .removingViewContext(.isTabRoot)
            }
            .transformEnvironment(\.frameForParentView) { $0[.tabView] = nil }
        }
        #elseif os(macOS)
        // Couchfin macOS (PLAN.md §3b T1): sheets are sheets. The player opens in its own window
        // (`MacPlayerWindow`); other full-screen routes open as a large sheet.
        .sheet(
            item: $coordinator.presentedSheet
        ) {
            coordinator.presentedSheet = nil
        } content: { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route
                    .destination
                    .removingViewContext(.isTabRoot)
            }
            .frame(minWidth: 520, minHeight: 480)
        }
        .onChange(of: coordinator.presentedFullScreen?.id, initial: true) {
            guard coordinator.presentedFullScreen?.route.id == MacPlayerWindow.routeID else { return }

            coordinator.presentedFullScreen = nil
            openWindow(id: MacPlayerWindow.windowID)
        }
        .sheet(
            item: Binding(
                get: { coordinator.presentedFullScreen?.route.id == MacPlayerWindow.routeID ? nil : coordinator.presentedFullScreen },
                set: { coordinator.presentedFullScreen = $0 }
            )
        ) { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route
                    .destination
                    .removingViewContext(.isTabRoot)
            }
            .frame(minWidth: 900, minHeight: 600)
            .background(.black)
        }
        #else
        .sheet(
            item: $coordinator.presentedSheet
        ) {
            coordinator.presentedSheet = nil
        } content: { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route
                    .destination
                    .removingViewContext(.isTabRoot)
            }
        }
        .presentation(
            $coordinator.presentedFullScreen,
            transition: .zoomIfAvailable(
                .init(
                    dimmingVisualEffect: .systemThickMaterialDark,
                    prefersScalePresentingView: false
                ),
                options: .init(
                    isInteractive: isPresentationInteractive,
                    modalPresentationCapturesStatusBarAppearance: true,
                    preferredPresentationSafeAreaInsets: .zero,
                ),
                otherwise: .slide(
                    .init(edge: .bottom),
                    options: .init(
                        isInteractive: isPresentationInteractive,
                        modalPresentationCapturesStatusBarAppearance: true
                    )
                )
            )
        ) { presentedRouteBinding in
            PreferencesView {
                NavigationInjectionView(coordinator: presentedRouteBinding.wrappedValue.coordinator) {
                    presentedRouteBinding.wrappedValue
                        .route
                        .destination
                        .removingViewContext(.isTabRoot)
                        .onPreferenceChange(PresentationControllerShouldDismissPreferenceKey.self) { newValue in
                            isPresentationInteractive = newValue
                        }
                }
            }
            .background(.black)
        }
        #endif
    }
}
