//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import UIKit

extension VideoPlayer {

    /// Couchfin: in tabletop (iPhone Duo half folded), draws a faint mirrored copy of the video under it,
    /// across the fold and behind the controls. Layout still comes from the reserved division region;
    /// this only adds a visual effect.
    ///
    /// A replicator layer duplicates the player's rendered layer tree in the render server, so the
    /// reflection is live for both mpv and AVPlayer without a second decode.
    final class TabletopReflectionView: UIView {

        override class var layerClass: AnyClass {
            CAReplicatorLayer.self
        }

        private var replicator: CAReplicatorLayer {
            // swiftlint:disable:next force_cast
            layer as! CAReplicatorLayer
        }

        /// The view whose bottom edge is the mirror line.
        weak var mirroredView: UIView?

        var isReflecting = false {
            didSet {
                guard isReflecting != oldValue else { return }

                setNeedsLayout()
            }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            clipsToBounds = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()

            guard isReflecting, let mirroredView, mirroredView.bounds.height > 0 else {
                replicator.instanceCount = 1
                replicator.instanceTransform = CATransform3DIdentity
                return
            }

            // Reflect about the video's bottom edge. The instance transform is applied around this
            // layer's center, so: flip vertically, then shift by twice the edge's distance from center.
            let mirrorLine = mirroredView.frame.maxY
            let shift = 2 * (mirrorLine - bounds.midY)

            replicator.instanceCount = 2
            replicator.instanceTransform = CATransform3DScale(CATransform3DMakeTranslation(0, shift, 0), 1, -1, 1)
            // Dim the copy; the fade view above it finishes the falloff.
            replicator.instanceAlphaOffset = -0.75
            replicator.instanceRedOffset = -0.4
            replicator.instanceGreenOffset = -0.4
            replicator.instanceBlueOffset = -0.4
        }
    }

    /// Couchfin: fades the tabletop reflection to black so it stays a hint and the controls stay readable.
    final class TabletopReflectionFadeView: UIView {

        override class var layerClass: AnyClass {
            CAGradientLayer.self
        }

        override init(frame: CGRect) {
            super.init(frame: frame)

            isUserInteractionEnabled = false
            backgroundColor = .clear

            // swiftlint:disable:next force_cast
            let gradient = layer as! CAGradientLayer
            gradient.colors = [
                UIColor.black.withAlphaComponent(0.25).cgColor,
                UIColor.black.withAlphaComponent(0.75).cgColor,
                UIColor.black.cgColor,
            ]
            gradient.locations = [0, 0.35, 0.7]
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}
