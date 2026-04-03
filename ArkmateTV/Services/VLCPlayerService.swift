import Foundation
import AVFoundation
import Combine

#if !targetEnvironment(simulator)
import MobileVLCKit
#endif

// MARK: - Shared VLC Option Builder
enum VLCPlaybackOptions {
    // iOS-safe global options:
    // Prefer stability over aggressive decode shortcuts on physical devices.
    static let globalLibraryOptions: [String] = [
        "--no-video-title-show",
        "--network-caching=3000",
        "--verbose=0"
    ]

    static func safeMediaOptionStrings(networkCaching: Int? = nil) -> [String] {
        let caching = networkCaching ?? 3000
        return [
            ":network-caching=\(caching)",
            ":no-video-title-show"
        ]
    }

    static func liveMediaOptionStrings(networkCaching: Int? = nil) -> [String] {
        let caching = networkCaching ?? 2000
        return [
            ":network-caching=\(caching)",
            ":live-caching=\(caching)",
            ":clock-jitter=0",
            ":clock-synchro=0",
            ":no-video-title-show"
        ]
    }

    static func softwareDecodeOptionStrings() -> [String] {
        [
            ":avcodec-hw=none",
            ":codec=avcodec",
            ":clock-jitter=0",
            ":clock-synchro=0",
            ":drop-late-frames",
            ":skip-frames"
        ]
    }

    static func vodSubtitleOptionStrings() -> [String] {
        [
            ":freetype-rel-fontsize=14",
            ":sub-text-scale=75"
        ]
    }

    static func defaultMediaOptionStrings(networkCaching: Int? = nil) -> [String] {
        safeMediaOptionStrings(networkCaching: networkCaching)
    }
}

// MARK: - Player State
enum PlayerState {
    case idle, loading, playing, paused, ended
    case error(String)
}

// MARK: - Video Player Engine Protocol
protocol VideoPlayerEngine {
    var isPlaying: Bool { get }
    var currentTime: Double { get }
    var duration: Double { get }
    var progress: Float { get }
    var onStateChange: ((PlayerState) -> Void)? { get set }
    
    func play(url: URL)
    func pause()
    func resume()
    func stop()
    func seek(to progress: Float)
    func skipForward(_ seconds: Int)
    func skipBackward(_ seconds: Int)
}

// MARK: - AVPlayer Wrapper (Simulator)
class AVPlayerWrapper: NSObject, VideoPlayerEngine {
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    
    var onStateChange: ((PlayerState) -> Void)?
    private(set) var isPlaying: Bool = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    var progress: Float { duration > 0 ? Float(currentTime / duration) : 0 }
    
    func play(url: URL) {
        stop()
        onStateChange?(.loading)
        
        debugLog("🎬 AVPlayer Loading: \(url.absoluteString)")
        
        let playerItem = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: playerItem)
        
        statusObserver = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                switch item.status {
                case .readyToPlay:
                    debugLog("✅ AVPlayer: Ready to play")
                    self?.duration = item.duration.seconds.isNaN ? 0 : item.duration.seconds
                    self?.player?.play()
                    self?.isPlaying = true
                    self?.onStateChange?(.playing)
                case .failed:
                    let errorMsg = item.error?.localizedDescription ?? "Unknown error"
                    debugLog("❌ AVPlayer Failed: \(errorMsg)")
                    self?.onStateChange?(.error(errorMsg))
                case .unknown:
                    debugLog("⏳ AVPlayer: Status unknown")
                @unknown default: break
                }
            }
        }
        
        let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            self?.currentTime = time.seconds
            self?.isPlaying = self?.player?.rate ?? 0 > 0
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(playerDidFinish), name: .AVPlayerItemDidPlayToEndTime, object: playerItem)
    }
    
    @objc private func playerDidFinish() { isPlaying = false; onStateChange?(.ended) }
    func pause() { player?.pause(); isPlaying = false; onStateChange?(.paused) }
    func resume() { player?.play(); isPlaying = true; onStateChange?(.playing) }
    
    func stop() {
        if let observer = timeObserver { player?.removeTimeObserver(observer); timeObserver = nil }
        statusObserver?.invalidate()
        NotificationCenter.default.removeObserver(self)
        player?.pause(); player = nil; isPlaying = false; onStateChange?(.idle)
    }
    
    func seek(to progress: Float) {
        guard duration > 0 else { return }
        let time = CMTime(seconds: Double(progress) * duration, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        player?.seek(to: time)
    }
    
    func skipForward(_ seconds: Int) {
        guard let player = player else { return }
        let newTime = CMTimeAdd(player.currentTime(), CMTime(seconds: Double(seconds), preferredTimescale: 1))
        player.seek(to: newTime)
    }
    
    func skipBackward(_ seconds: Int) {
        guard let player = player else { return }
        let newTime = CMTimeSubtract(player.currentTime(), CMTime(seconds: Double(seconds), preferredTimescale: 1))
        player.seek(to: newTime)
    }
    
    func getPlayer() -> AVPlayer? { return player }
}

// MARK: - VLC Wrapper (Real Device)
#if !targetEnvironment(simulator)
class VLCPlayerWrapper: NSObject, VideoPlayerEngine, VLCMediaPlayerDelegate {
    let mediaPlayer: VLCMediaPlayer
    private var updateTimer: Timer?
    
    var onStateChange: ((PlayerState) -> Void)?
    private(set) var isPlaying: Bool = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    var progress: Float { return mediaPlayer.position }
    
    override init() {
        mediaPlayer = VLCMediaPlayer(options: VLCPlaybackOptions.globalLibraryOptions)
        super.init()
        mediaPlayer.delegate = self
        debugLog("🧩 [VLCWrapper] library options: \(VLCPlaybackOptions.globalLibraryOptions)")
    }
    
    func play(url: URL) {
        let runOnMain = { [weak self] in
            guard let self else { return }

            self.onStateChange?(.loading)
            let currentDrawable = self.mediaPlayer.drawable as? NSObject
            self.mediaPlayer.stop()

            let media = VLCMedia(url: url)
            let optionStrings = VLCPlaybackOptions.safeMediaOptionStrings(networkCaching: 3000)
            let debugName = url.lastPathComponent
            debugLog("🎬 [VLCWrapper] stream=\"\(debugName)\" hwDecodeMode=auto (iOS safe profile)")
            debugLog("🧩 [VLCWrapper] applying media options: \(optionStrings)")
            optionStrings.forEach { media.addOption($0) }

            self.mediaPlayer.media = media
            if let drawable = currentDrawable {
                self.mediaPlayer.drawable = drawable
            }
            self.mediaPlayer.play()

            self.updateTimer?.invalidate()
            self.updateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                guard let self = self, self.mediaPlayer.media != nil else { return }
                self.currentTime = Double(self.mediaPlayer.time.intValue) / 1000
                self.duration = Double(self.mediaPlayer.media?.length.intValue ?? 0) / 1000
                self.isPlaying = self.mediaPlayer.isPlaying
            }
        }

        if Thread.isMainThread {
            runOnMain()
        } else {
            DispatchQueue.main.async(execute: runOnMain)
        }
    }
    
    func pause() { mediaPlayer.pause(); isPlaying = false; onStateChange?(.paused) }
    func resume() { mediaPlayer.play(); isPlaying = true; onStateChange?(.playing) }
    
    func stop() {
        updateTimer?.invalidate(); updateTimer = nil
        mediaPlayer.stop(); isPlaying = false; onStateChange?(.idle)
    }
    
    func seek(to progress: Float) { mediaPlayer.position = progress }
    func skipForward(_ seconds: Int) { mediaPlayer.jumpForward(Int32(seconds)) }
    func skipBackward(_ seconds: Int) { mediaPlayer.jumpBackward(Int32(seconds)) }
    
    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            switch self.mediaPlayer.state {
            case .playing: self.isPlaying = true; self.onStateChange?(.playing)
            case .paused: self.isPlaying = false; self.onStateChange?(.paused)
            case .error: self.onStateChange?(.error("Oynatma hatası"))
            case .ended, .stopped: self.isPlaying = false; self.onStateChange?(.ended)
            case .buffering, .opening: self.onStateChange?(.loading)
            default: break
            }
        }
    }
}
#endif
