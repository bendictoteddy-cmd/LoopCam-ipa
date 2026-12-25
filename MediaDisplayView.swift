import SwiftUI
import AVFoundation
import UIKit

/// Displays what LoopCam is playing: an imported video, a photo,
/// the live camera, or an empty state. All display modes are
/// in-app only.
struct MediaDisplayView: UIViewRepresentable {
    @ObservedObject var engine: MediaEngine

    func makeUIView(context: Context) -> MediaDisplayUIView {
        MediaDisplayUIView()
    }

    func updateUIView(_ view: MediaDisplayUIView, context: Context) {
        view.configure(engine: engine)
    }
}

final class MediaDisplayUIView: UIView {
    private let playerLayer = AVPlayerLayer()
    private let photoView = UIImageView()
    private var cameraLayer: AVCaptureVideoPreviewLayer?
    private var boundEngine: MediaEngine?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.addSublayer(playerLayer)
        photoView.contentMode = .scaleAspectFit
        photoView.isHidden = true
        addSubview(photoView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
        photoView.frame = bounds
        cameraLayer?.frame = bounds
    }

    func configure(engine: MediaEngine) {
        if boundEngine !== engine {
            boundEngine = engine
        }
        // Camera live view
        if engine.isCameraLive {
            playerLayer.isHidden = true
            photoView.isHidden = true
            if cameraLayer == nil {
                attachCameraLayer()
            }
            return
        }
        removeCameraLayer()

        guard let item = engine.currentItem else {
            playerLayer.isHidden = true
            photoView.isHidden = true
            return
        }
        switch item.kind {
        case .video:
            playerLayer.player = engine.player
            playerLayer.isHidden = false
            photoView.isHidden = true
            playerLayer.videoGravity = engine.displayMode == .fill ? .resizeAspectFill : .resizeAspect
        case .photo:
            playerLayer.isHidden = true
            playerLayer.player = nil
            photoView.isHidden = false
            photoView.image = UIImage(contentsOfFile: item.fileURL.path)
            photoView.contentMode = engine.displayMode == .fill ? .scaleAspectFill : .scaleAspectFit
        }
    }

    private func attachCameraLayer() {
        let session = StreamEngine.shared.captureSession
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.frame = bounds
        self.layer.addSublayer(layer)
        cameraLayer = layer
    }

    private func removeCameraLayer() {
        cameraLayer?.removeFromSuperlayer()
        cameraLayer = nil
    }
}
