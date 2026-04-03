import Foundation
import AVFoundation
import Combine
import MobileVLCKit

enum StreamMode {
    case live
    case vod
}

enum PlayerEngine {
    case avplayer
    case vlc
}

@MainActor
final class VLCPlayerService: ObservableObject {
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var errorMessage: String?

    private let service = iOSPlayerService.shared
    private var cancellables = Set<AnyCancellable>()

    var mediaPlayer: VLCMediaPlayer {
        service.mediaPlayerInstance
    }

    init() {
        service.$isPlaying
            .receive(on: RunLoop.main)
            .sink { [weak self] playing in
                self?.isPlaying = playing
            }
            .store(in: &cancellables)

        service.$errorMsg
            .receive(on: RunLoop.main)
            .sink { [weak self] message in
                self?.errorMessage = message
            }
            .store(in: &cancellables)
    }

    func play(url: URL, mode: StreamMode) {
        service.configureBackend(isLive: mode == .live)
        service.load(url: url)
        service.play()
    }

    func stop() {
        service.stopAndReleaseVideoOutput()
    }

    func togglePlayPause() {
        if service.isPlaying {
            service.pause()
        } else {
            service.play()
        }
    }

    func setVolume(_ volume: Float) {
        let normalized = max(0, min(1, volume))
        service.setVolume(Int(normalized * 100))
    }
}

@MainActor
final class HybridPlayerService: ObservableObject {
    @Published var activeEngine: PlayerEngine = .vlc
    @Published var isPlaying: Bool = false

    let vlcService = VLCPlayerService()
    var avPlayer = AVPlayer()

    private var currentURL: URL?
    private var currentMode: StreamMode = .vod
    private var volume: Float = 1.0
    private var fallbackTriggeredForCurrentItem = false

    private var avItemStatusObserver: NSKeyValueObservation?
    private var avTimeControlObserver: NSKeyValueObservation?
    private var avItemDidEndObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    init() {
        bindEngineState()
        observeAVPlayerState()
    }

    deinit {
        avItemStatusObserver?.invalidate()
        avTimeControlObserver?.invalidate()
        if let observer = avItemDidEndObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func play(url: URL, mode: StreamMode) {
        currentURL = url
        currentMode = mode

        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "mp4" || ext == "mov" {
            routeToAVPlayer(url: url, mode: mode)
        } else {
            routeToVLC(url: url, mode: mode)
        }
    }

    func stop() {
        switch activeEngine {
        case .avplayer:
            avPlayer.pause()
            avPlayer.replaceCurrentItem(with: nil)
            isPlaying = false
        case .vlc:
            vlcService.stop()
            isPlaying = false
        }
    }

    func togglePlayPause() {
        switch activeEngine {
        case .avplayer:
            if avPlayer.timeControlStatus == .playing || avPlayer.rate > 0 {
                avPlayer.pause()
                isPlaying = false
            } else {
                avPlayer.play()
                isPlaying = true
            }
        case .vlc:
            vlcService.togglePlayPause()
        }
    }

    func setVolume(_ volume: Float) {
        let normalized = max(0, min(1, volume))
        self.volume = normalized

        switch activeEngine {
        case .avplayer:
            avPlayer.volume = normalized
        case .vlc:
            vlcService.setVolume(normalized)
        }
    }

    private func bindEngineState() {
        vlcService.$isPlaying
            .receive(on: RunLoop.main)
            .sink { [weak self] playing in
                guard let self else { return }
                guard self.activeEngine == .vlc else { return }
                self.isPlaying = playing
            }
            .store(in: &cancellables)
    }

    private func observeAVPlayerState() {
        avTimeControlObserver = avPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.activeEngine == .avplayer else { return }
                self.isPlaying = (player.timeControlStatus == .playing)
            }
        }
    }

    private func routeToAVPlayer(url: URL, mode: StreamMode) {
        fallbackTriggeredForCurrentItem = false
        activeEngine = .avplayer
        isPlaying = false

        vlcService.stop()

        let item = AVPlayerItem(url: url)
        observeAVItemStatus(item: item, sourceURL: url, mode: mode)
        observeAVItemDidEnd(item: item)

        avPlayer.replaceCurrentItem(with: item)
        avPlayer.volume = volume
        avPlayer.play()
    }

    private func observeAVItemStatus(item: AVPlayerItem, sourceURL: URL, mode: StreamMode) {
        avItemStatusObserver?.invalidate()
        avItemStatusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.activeEngine == .avplayer else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.isPlaying = true
                case .failed:
                    self.switchToVLCFallback(url: sourceURL, mode: mode)
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    private func observeAVItemDidEnd(item: AVPlayerItem) {
        if let observer = avItemDidEndObserver {
            NotificationCenter.default.removeObserver(observer)
        }

        avItemDidEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.activeEngine == .avplayer else { return }
                self.isPlaying = false
            }
        }
    }

    private func switchToVLCFallback(url: URL, mode: StreamMode) {
        guard activeEngine == .avplayer else { return }
        guard !fallbackTriggeredForCurrentItem else { return }
        fallbackTriggeredForCurrentItem = true

        debugLog("⚠️ [Hybrid] AVPlayer failed, switching to VLC fallback: \(url.absoluteString)")

        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        isPlaying = false

        routeToVLC(url: url, mode: mode)
    }

    private func routeToVLC(url: URL, mode: StreamMode) {
        activeEngine = .vlc
        avItemStatusObserver?.invalidate()
        avItemStatusObserver = nil
        vlcService.play(url: url, mode: mode)
    }
}
