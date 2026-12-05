//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import AVFoundation
import MPVUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension VideoPlayer {

    /// Couchfin: in tabletop (iPhone Duo half folded), shows a mirrored, fading copy of the picture below
    /// the fold, behind the controls.
    ///
    /// The copy is live and frame-locked: it is a second video layer fed the same frames as the player's
    /// own (mpv: through the vendored MPVUI mirror hook; AVPlayer: a second `AVPlayerLayer`). The real
    /// video layer is never copied or sampled: on device it is composited on a hardware path, and copying
    /// it (replicator layers) blanks the original, while sampled stills lag behind the picture.
    final class TabletopReflectionView: UIView {

        /// Strength of the reflection right at the fold.
        private static let peakAlpha: Float = 0.6

        /// Flipped vertically; holds the mirror layer.
        private let mirrorHost = UIView()
        private let fadeMask = CAGradientLayer()

        private var mirrorLayer: CALayer?
        private weak var mirroredMPVPlayer: MPVPlayer?
        private weak var mirroredAVPlayer: AVPlayer?

        /// The mirrored video rectangle, in this view's coordinates.
        private var mirroredRect: CGRect = .zero

        override init(frame: CGRect) {
            super.init(frame: frame)

            isUserInteractionEnabled = false
            clipsToBounds = true
            backgroundColor = .clear
            accessibilityElementsHidden = true

            mirrorHost.isUserInteractionEnabled = false
            mirrorHost.layer.opacity = Self.peakAlpha
            // Flip vertically about its own center: a mirror image.
            mirrorHost.transform = CGAffineTransform(scaleX: 1, y: -1)
            addSubview(mirrorHost)

            fadeMask.colors = [
                UIColor.white.cgColor,
                UIColor.white.withAlphaComponent(0.45).cgColor,
                UIColor.white.withAlphaComponent(0).cgColor,
            ]
            fadeMask.locations = [0, 0.4, 0.85]
            layer.mask = fadeMask
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        /// Mirrors `player`, or stops mirroring with nil. Calling again with the same player does nothing.
        func mirror(_ player: any MediaPlayer?) {
            switch player {
            case let player as MPVMediaPlayer where player.player.videoOutput == .sampleBuffer:
                guard mirroredMPVPlayer !== player.player else { return }

                detach()

                let layer = AVSampleBufferDisplayLayer()
                layer.videoGravity = .resize
                install(layer)
                player.player.setVideoMirror(layer)
                mirroredMPVPlayer = player.player

            case let player as AVMediaPlayer:
                guard mirroredAVPlayer !== player.player else { return }

                detach()

                let layer = AVPlayerLayer(player: player.player)
                layer.videoGravity = .resize
                install(layer)
                mirroredAVPlayer = player.player

            default:
                // Metal output (mpv) or no player: nothing to mirror from.
                detach()
            }
        }

        private func install(_ layer: CALayer) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.frame = mirrorHost.bounds
            mirrorHost.layer.addSublayer(layer)
            CATransaction.commit()

            mirrorLayer = layer
        }

        private func detach() {
            mirroredMPVPlayer?.setVideoMirror(nil)
            mirroredMPVPlayer = nil

            (mirrorLayer as? AVPlayerLayer)?.player = nil
            mirroredAVPlayer = nil

            mirrorLayer?.removeFromSuperlayer()
            mirrorLayer = nil
        }

        /// - Parameters:
        ///   - videoRect: where the picture sits, in this view's coordinates.
        ///   - mirrorLine: the y (in this view's coordinates) to mirror about, the fold.
        func layout(videoRect: CGRect, mirrorLine: CGFloat) {
            let mirrored = CGRect(
                x: videoRect.minX,
                y: 2 * mirrorLine - videoRect.maxY,
                width: videoRect.width,
                height: videoRect.height
            )

            guard mirrored != mirroredRect || fadeMask.frame != bounds else { return }

            mirroredRect = mirrored
            // `frame` is undefined with a transform; position by bounds and center.
            mirrorHost.bounds = CGRect(origin: .zero, size: mirrored.size)
            mirrorHost.center = CGPoint(x: mirrored.midX, y: mirrored.midY)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mirrorLayer?.frame = mirrorHost.bounds
            fadeMask.frame = bounds
            CATransaction.commit()
        }
    }
}
#endif
