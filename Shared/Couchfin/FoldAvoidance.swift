//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension View {

    /// Couchfin: keeps this view off the iPhone Duo fold while the device is partly folded.
    ///
    /// Propped up in tabletop, a fold across the view moves it down to start just below the fold,
    /// so its controls sit on the flat bottom half. Folded like a book, a fold down the view moves
    /// it into the trailing half. The move is worked out when the device folds, rotates or resizes,
    /// not while scrolling, so scrolled content doesn't jump around. Does nothing on devices
    /// without a fold.
    ///
    /// The view's top leading corner must stay put when space is added before it, as it does for
    /// a view in a vertical stack or one that fills its container.
    @ContentBuilder
    func avoidingFold() -> some View {
        modifier(FoldAvoidingModifier())
    }
}

/// Space added before a view to move it off the fold.
private struct FoldShift: Equatable {

    var top: CGFloat = 0
    var leading: CGFloat = 0
}

private struct FoldAvoidingModifier: ViewModifier {

    @State
    private var shift = FoldShift()

    @State
    private var tracker = FoldTracker()

    @ContentBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            content
                .padding(.top, shift.top)
                .padding(.leading, shift.leading)
                .onGeometryChange(for: FoldSnapshot.self) { proxy in
                    let folds = proxy.reservedRegions(kind: .division)
                    let origin = proxy.frame(in: .global).origin

                    return FoldSnapshot(
                        folds: folds.map(\.frame),
                        foldIDs: folds.map(\.id),
                        screenFolds: folds.map {
                            $0.frame.offsetBy(dx: origin.x, dy: origin.y).integral
                        },
                        size: proxy.size
                    )
                } action: { snapshot in
                    tracker.latest = snapshot

                    let key = snapshot.key(current: shift)

                    guard key != tracker.key else { return }

                    tracker.key = key
                    // Not animated: the measured size must include all of the added space to
                    // work out the view's own size.
                    shift = snapshot.shift(current: shift)

                    // A rotation also moves scrolled content while it settles, which reads like
                    // scrolling. Work it out again once things are still.
                    tracker.settle {
                        guard let latest = tracker.latest as? FoldSnapshot else { return }

                        shift = latest.shift(current: shift)
                        tracker.key = latest.key(current: shift)
                    }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// What the modifier last worked out from, kept out of view state so updating it redraws nothing.
private final class FoldTracker {

    var key: AnyHashable?
    var latest: Any?

    private var settleTask: Task<Void, Never>?

    func settle(_ action: @escaping @MainActor () -> Void) {
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))

            guard !Task.isCancelled else { return }

            action()
        }
    }
}

#if os(iOS)
@available(iOS 27.1, *)
private struct FoldSnapshot: Equatable {

    /// What the move depends on: the folds, where they sit on screen, and the view's own size.
    /// Scrolling moves the view but changes none of these.
    private struct Key: Hashable {

        let foldIDs: [ReservedRegion.ID]
        let screenFolds: [CGRect]
        let width: CGFloat
        let height: CGFloat
    }

    /// Fold frames, in the coordinates of the view including its added space, leading edge first.
    let folds: [CGRect]
    let foldIDs: [ReservedRegion.ID]
    /// Fold frames on screen.
    let screenFolds: [CGRect]
    let size: CGSize

    func key(current: FoldShift) -> AnyHashable {
        Key(
            foldIDs: foldIDs,
            screenFolds: screenFolds,
            width: size.width - current.leading,
            height: size.height - current.top
        )
    }

    /// The space to add before the view, given the space added now.
    func shift(current: FoldShift) -> FoldShift {
        // The view's own size, without the added space. With the added space included in the
        // measured view, the view's natural top leading corner is always at 0.
        let width = size.width - current.leading
        let height = size.height - current.top

        let crossing = folds.filter {
            $0.minX < width && $0.maxX > 0 && $0.minY < height && $0.maxY > 0
        }

        return FoldShift(
            // Tabletop: the fold runs across the view.
            top: crossing.filter { $0.width > $0.height }.map(\.maxY).max() ?? 0,
            // Book: the fold runs down the view.
            leading: crossing.filter { $0.height > $0.width }.map(\.maxX).max() ?? 0
        )
    }
}
#endif
