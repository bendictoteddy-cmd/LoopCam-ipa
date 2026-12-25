import Foundation
import AVFoundation
import UIKit

/// Plays the user's imported media: videos with optional looping,
/// photos shown for a fixed dwell time, auto-advance, and manual
/// prev/next. Feeds the rendered frame (or the live camera) to the
/// stream engine as the application-owned video source.
final class MediaEngine: NSObject, ObservableObject {
    static let shared = MediaEngine()

    @Published var currentIndex: Int = 0
    @Published var isPlaying: Bool = false
    @Published var loopEnabled: Bool = true
    @Published var currentSource: MediaStore.Source = .library
    @Published var isCameraLive: Bool = false

    enum DisplayMode: String, CaseIterable, Identifiable {
        case fit
        case fill
        case loopMode
        var id: String { rawValue }
        var label: String {
            switch self {
            case .fit: return "Fit"
            case .fill: return "Fill"
            case .loopMode: return "Loop"
            }
        }
    }
    @Published var displayMode: DisplayMode = .fit

    let player = AVPlayer()
    private var photoDwellTimer: Timer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    var store: MediaStore { .shared }
    var currentItem: MediaItem? {
        let items = store.items
        guard !items.isEmpty else { return nil }
        return items[abs(currentIndex) % items.count]
    }

    override init() {
        super.init()
        player.actionAtItemEnd = .none
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.loopEnabled {
                self.player.seek(to: .zero)
                self.player.play()
            } else {
                self.advance(by: 1)
            }
        }
    }

    func activate() {
        isPlaying = true
        if currentSource == .camera {
            isCameraLive = true
        } else {
            playCurrent()
        }
    }

    func deactivate() {
        isPlaying = false
        isCameraLive = false
        player.pause()
        photoDwellTimer?.invalidate()
    }

    func setSource(_ source: MediaStore.Source) {
        currentSource = source
        store.lastSelectedSource = source
        isCameraLive = (source == .camera && isPlaying)
        if source != .camera {
            photoDwellTimer?.invalidate()
            playCurrent()
        }
    }

    func advance(by delta: Int) {
        guard !store.items.isEmpty else { return }
        currentIndex = (currentIndex + delta) % store.items.count
        if currentIndex < 0 { currentIndex += store.items.count }
        if isPlaying { playCurrent() }
    }

    func previous() { advance(by: -1) }
    func next() { advance(by: 1) }

    func togglePlayPause() {
        if isPlaying {
            deactivate()
        } else {
            activate()
        }
    }

    private func playCurrent() {
        photoDwellTimer?.invalidate()
        guard let item = currentItem else { return }
        let playerItem = AVPlayerItem(url: item.fileURL)
        player.replaceCurrentItem(with: playerItem)
        if item.kind == .video {
            StreamEngine.shared.bind(player: player, item: playerItem)
            player.play()
        } else {
            player.pause()
            player.replaceCurrentItem(with: nil)
            if let image = UIImage(contentsOfFile: item.fileURL.path) {
                StreamEngine.shared.showPhoto(image)
            }
            photoDwellTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { [weak self] _ in
                guard let self, self.isPlaying, self.currentSource != .camera else { return }
                self.advance(by: 1)
            }
        }
    }
}
