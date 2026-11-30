import AVFoundation
import QuartzCore
import SwiftUI
import UIKit

/// Hosts the process-wide `AVPlayerLayer`.
///
/// `AVPlayerLayer` may only live in one superlayer, so this view steals it from
/// whoever had it. When the car window appears the picture moves there and the
/// phone view goes black; when the car disconnects it moves back. Doing this
/// explicitly is the only way to share one `AVPlayer` between two screens.
public final class PlayerLayerHostView: UIView {
    private let surface: AVPlayerLayer

    public init(surface: AVPlayerLayer) {
        self.surface = surface
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false
        layer.addSublayer(surface)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        CATransaction.commit()
    }

    /// Reclaim the layer when this view returns to a window.
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        if surface.superlayer !== layer {
            surface.removeFromSuperlayer()
            layer.addSublayer(surface)
        }
    }
}

/// SwiftUI wrapper around `PlayerLayerHostView`.
public struct PlayerSurfaceView: UIViewRepresentable {
    private let surface: AVPlayerLayer

    public init(surface: AVPlayerLayer) {
        self.surface = surface
    }

    public func makeUIView(context: Context) -> PlayerLayerHostView {
        PlayerLayerHostView(surface: surface)
    }

    public func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {}
}
