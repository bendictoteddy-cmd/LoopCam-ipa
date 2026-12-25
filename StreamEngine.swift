import Foundation
import AVFoundation
import CoreVideo
import QuartzCore
import WebRTC
import UIKit

/// The application-owned video stream. Frames come only from
/// LoopCam's own media engine: an imported video being played, an
/// imported photo, or the live camera while LoopCam is in the
/// foreground with camera permission granted. The frames are sent to
/// a browser on the local Wi-Fi via WebRTC. This never replaces or
/// overrides any system-wide camera behavior on the device.
final class StreamEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = StreamEngine()

    private let factory: RTCPeerConnectionFactory
    private let videoSource: RTCVideoSource
    private let capturer = RTCVideoCapturer()
    let videoTrack: RTCVideoTrack

    /// Publishes the currently playing imported video.
    private var playerOutput: AVPlayerItemVideoOutput?
    private weak var boundPlayer: AVPlayer?
    private(set) var staticImage: UIImage?
    private var frameTimer: Timer?

    // Camera pipeline (app-owned, foreground only).
    let captureSession = AVCaptureSession()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.loopcam.capturesession")
    private(set) var cameraConfigured = false

    private override init() {
        let encoderFactory = RTCDefaultVideoEncoderFactory()
        let decoderFactory = RTCDefaultVideoDecoderFactory()
        factory = RTCPeerConnectionFactory(encoderFactory: encoderFactory, decoderFactory: decoderFactory)
        videoSource = factory.videoSource()
        videoTrack = factory.videoTrack(with: videoSource, trackId: "loopcam0")
        super.init()
    }

    // MARK: - Frame publishing

    func startPublishing() {
        guard frameTimer == nil else { return }
        frameTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.publishFrame()
        }
    }

    func stopPublishing() {
        frameTimer?.invalidate()
        frameTimer = nil
        stopCamera()
        playerOutput = nil
        staticImage = nil
    }

    func bind(player: AVPlayer, item: AVPlayerItem) {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        item.add(output)
        playerOutput = output
        boundPlayer = player
        staticImage = nil
    }

    func showPhoto(_ image: UIImage) {
        playerOutput = nil
        staticImage = image
    }

    private func publishFrame() {
        if let output = playerOutput {
            let time = boundPlayer?.currentTime() ?? .zero
            if let pb = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
                publishPixelBuffer(pb)
            }
        } else if let image = staticImage {
            if let pb = image.pixelBuffer(width: 720, height: Int(720 * image.size.height / max(image.size.width, 1))) {
                publishPixelBuffer(pb)
            }
        }
    }

    private func publishPixelBuffer(_ pb: CVPixelBuffer) {
        let buffer = RTCCVPixelBuffer(pixelBuffer: pb)
        let ts = Int64(CACurrentMediaTime() * 1_000_000_000)
        let frame = RTCVideoFrame(buffer: buffer, rotation: RTCVideoRotation(rawValue: 0)!, timeStampNs: ts)
        videoSource.capturer(capturer, didCapture: frame)
    }

    // MARK: - Camera (legitimate in-app capture)

    /// Requests standard camera permission and starts in-app capture.
    /// Returns via callback whether permission was granted.
    func requestCameraAndStart(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startCamera(completion: completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    granted ? self?.startCamera(completion: completion) : completion(false)
                }
            }
        default:
            completion(false)
        }
    }

    private func startCamera(completion: @escaping (Bool) -> Void) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.cameraConfigured {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                        ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device) else {
                    DispatchQueue.main.async { completion(false) }
                    return
                }
                self.captureSession.beginConfiguration()
                self.captureSession.sessionPreset = .hd1280x720
                if self.captureSession.canAddInput(input) { self.captureSession.addInput(input) }
                self.videoDataOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                ]
                self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
                self.videoDataOutput.setSampleBufferDelegate(self, queue: self.sessionQueue)
                if self.captureSession.canAddOutput(self.videoDataOutput) { self.captureSession.addOutput(self.videoDataOutput) }
                self.captureSession.commitConfiguration()
                self.cameraConfigured = true
            }
            self.captureSession.startRunning()
            DispatchQueue.main.async { completion(true) }
        }
    }

    func stopCamera() {
        sessionQueue.async { [weak self] in
            guard let self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        publishPixelBuffer(pb)
    }

    // MARK: - Peer connection factory for the LAN server

    func makePeerConnection(config: RTCConfiguration, delegate: RTCPeerConnectionDelegate) -> RTCPeerConnection? {
        factory.peerConnection(with: config, iceServers: [], delegate: delegate)
    }
}

extension UIImage {
    /// Renders the image into a 420f pixel buffer for WebRTC publishing.
    func pixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        guard let buffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width, height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cg = self.cgImage else { return nil }
        let w = CGFloat(width), h = w * self.size.height / self.size.width
        context.draw(cg, in: CGRect(x: 0, y: (CGFloat(height) - h) / 2, width: w, height: h))
        return buffer
    }
}
