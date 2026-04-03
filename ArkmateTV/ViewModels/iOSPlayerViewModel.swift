// MARK: - iOSPlayerViewModel.swift
// Antigravity Edition - Bridges UI to iOSPlayerService
// Compatible with existing service API

import Foundation
import Combine
import SwiftUI

// MARK: - Player State
enum iOSPlayerState: Equatable {
    case idle
    case loading
    case playing
    case paused
    case buffering
    case error(String)
}

// MARK: - Track Models
struct AudioTrack: Identifiable, Hashable {
    let id: Int32
    let name: String
}

struct SubtitleTrack: Identifiable, Hashable {
    let id: Int32
    let name: String
}

// MARK: - ViewModel
@MainActor
class iOSPlayerViewModel: ObservableObject {
    
    // MARK: - Service
    private let service = iOSPlayerService.shared
    
    // MARK: - Published Properties
    @Published var isPlaying: Bool = false
    @Published var state: iOSPlayerState = .idle
    @Published var progress: Double = 0.0 // 0.0 - 1.0
    @Published var currentTime: Double = 0 // seconds
    @Published var duration: Double = 0 // seconds
    @Published var volume: Float = 100
    @Published var isMuted: Bool = false
    @Published var playbackSpeed: Float = 1.0
    
    // Time Labels
    @Published var currentTimeText: String = "00:00"
    @Published var totalTimeText: String = "00:00"
    
    // Status
    @Published var statusMessage: String = ""
    @Published var isBuffering: Bool = false
    @Published var errorMessage: String?
    
    // Track Properties
    @Published var audioTracks: [AudioTrack] = []
    @Published var subtitleTracks: [SubtitleTrack] = []
    @Published var currentAudioTrackId: Int32 = -1
    @Published var currentSubtitleTrackId: Int32 = -1
    
    // Playback Metadata
    var playbackStreamId: String?
    var isLiveStreamMode: Bool = true
    private var didApplyInitialTrackPreferences: Bool = false
    
    // EPG
    @Published var currentProgram: EPGProgram?
    @Published var nextProgram: EPGProgram?
    @Published var dailyEPG: [EPGProgram] = [] // NEW: Full list
    
    // Resolution
    @Published var videoResolution: String = ""
    
    // Cast / Renderer
    @Published var castDevices: [PlaybackCastDevice] = []
    @Published var isSearchingCastDevices: Bool = false
    @Published var activeCastDeviceName: String?
    
    // Current Stream Info
    var currentStreamId: Int?
    var currentStreamName: String = ""
    
    // MARK: - Smart Seek State
    @Published var activeSeekPreview: Double? = nil
    var accumulatedSeek: Double = 0
    private var seekWorkItem: DispatchWorkItem?
    
    // Flag to prevent UI jitter during seeking
    var isSeeking: Bool = false
    
    private var cancellables = Set<AnyCancellable>()
    private var lastProgressTickAt: Date = .distantPast
    private var lastRequestedPlayURL: URL?
    private var lastRequestedPlayAt: Date = .distantPast
    private var lastNonZeroVolume: Float = 100
    
    // MARK: - Computed Properties
    var isLive: Bool { duration == 0 }
    var isBusy: Bool { isBuffering || state == .loading }
    
    var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(self.volume) },
            set: { self.setVolume(Float($0)) }
        )
    }
    
    var progressBinding: Binding<Double> {
        Binding(
            get: { self.progress },
            set: { self.seek(to: $0) }
        )
    }
    
    // MARK: - Init
    init() {
        bindToService()
    }
    
    private func bindToService() {
        // Bind to iOSPlayerService published properties
        service.$isPlaying.receive(on: DispatchQueue.main).sink { [weak self] playing in
            guard let self = self else { return }

            if playing {
                self.isPlaying = true
                self.state = .playing
                return
            }

            // AVPlayer may briefly report not-playing while frames continue.
            // Avoid flipping UI to paused if timeline is still advancing.
            let recentlyProgressed = Date().timeIntervalSince(self.lastProgressTickAt) < 1.2
            if !recentlyProgressed {
                self.isPlaying = false
                self.state = self.isBuffering ? .buffering : .paused
            }
        }.store(in: &cancellables)
        
        service.$errorMsg.receive(on: DispatchQueue.main).sink { [weak self] error in
            if let error = error {
                self?.state = .error(error)
                self?.errorMessage = error
            }
        }.store(in: &cancellables)
        
        // Time/Duration updates
        service.$time.receive(on: DispatchQueue.main).sink { [weak self] time in
            guard let self = self else { return }
            // If user is actively seeking or previewing, ignore updates from VLC to prevent jumping back
            if self.isSeeking || self.activeSeekPreview != nil { return }
            
            let previousTime = self.currentTime
            self.currentTime = time
            self.currentTimeText = self.formatTime(time)
            if self.duration > 0 {
                self.progress = time / self.duration
            }

            if time > previousTime + 0.05 {
                self.lastProgressTickAt = Date()
                if !self.isPlaying {
                    self.isPlaying = true
                    self.state = .playing
                }
            }
        }.store(in: &cancellables)
        
        service.$duration.receive(on: DispatchQueue.main).sink { [weak self] dur in
            guard let self = self else { return }
            self.duration = dur
            self.totalTimeText = self.formatTime(dur)
        }.store(in: &cancellables)

        service.$isBuffering.receive(on: DispatchQueue.main).sink { [weak self] buffering in
            guard let self = self else { return }
            self.isBuffering = buffering
            if buffering {
                self.state = .buffering
            } else if self.isPlaying {
                self.state = .playing
            }
        }.store(in: &cancellables)
        
        // Audio/Subtitle tracks
        service.$audioTracks.receive(on: DispatchQueue.main).sink { [weak self] tracks in
            self?.audioTracks = tracks.enumerated().map { AudioTrack(id: Int32($0.offset), name: $0.element) }
        }.store(in: &cancellables)
        
        service.$subtitleTracks.receive(on: DispatchQueue.main).sink { [weak self] tracks in
            guard let self = self else { return }
            self.subtitleTracks = tracks.enumerated().map { SubtitleTrack(id: Int32($0.offset), name: $0.element) }
            self.applyInitialTrackPreferencesIfNeeded()
        }.store(in: &cancellables)
        
        service.$currentAudioIndex.receive(on: DispatchQueue.main).sink { [weak self] index in
            self?.currentAudioTrackId = Int32(index)
        }.store(in: &cancellables)
        
        service.$currentSubtitleIndex.receive(on: DispatchQueue.main).sink { [weak self] index in
            self?.currentSubtitleTrackId = Int32(index)
        }.store(in: &cancellables)
        
        service.$videoResolution.receive(on: DispatchQueue.main).sink { [weak self] res in
            self?.videoResolution = res
        }.store(in: &cancellables)
        
        service.$castDevices.receive(on: DispatchQueue.main).sink { [weak self] devices in
            self?.castDevices = devices
        }.store(in: &cancellables)
        
        service.$isSearchingCastDevices.receive(on: DispatchQueue.main).sink { [weak self] searching in
            self?.isSearchingCastDevices = searching
        }.store(in: &cancellables)
        
        service.$activeCastDeviceName.receive(on: DispatchQueue.main).sink { [weak self] name in
            self?.activeCastDeviceName = name
        }.store(in: &cancellables)
    }
    
    // MARK: - Playback Commands
    func play(url: URL, title: String = "", streamId: String? = nil, isLiveStream: Bool = true) {
        let now = Date()
        if lastRequestedPlayURL == url, now.timeIntervalSince(lastRequestedPlayAt) < 0.9 {
            // Ignore rapid duplicate play triggers (full-screen transitions / repeated taps).
            return
        }
        lastRequestedPlayURL = url
        lastRequestedPlayAt = now

        // Reset state first to prevent stale duration/time from previous video
        resetState()
        
        playbackStreamId = streamId
        isLiveStreamMode = isLiveStream
        didApplyInitialTrackPreferences = false
        
        currentStreamName = title
        state = .loading
        isBuffering = true
        service.load(url: url, streamName: title)
        debugLog("▶️ [VM] Playing: \(title.isEmpty ? url.lastPathComponent : title)")
    }
    
    func togglePlayPause() {
        if isPlaying {
            service.pause()
        } else {
            service.play()
        }
    }
    
    func pause() {
        service.pause()
    }
    
    func stop() {
        service.pause()
        resetState()
    }
    
    func seek(to percentage: Double) {
        let targetTime = percentage * duration
        service.setTime(targetTime)
    }
    
    func seekForward(seconds: Int = 10) {
        performSmartSeek(seconds: Double(seconds))
    }
    
    func seekBackward(seconds: Int = 10) {
        performSmartSeek(seconds: Double(-seconds))
    }
    
    // Direct Seek (for resume)
    func seekToTime(_ seconds: Double) {
        service.setTime(seconds)
    }
    
    private func performSmartSeek(seconds: Double) {
        seekWorkItem?.cancel()
        
        accumulatedSeek += seconds
        
        let current = activeSeekPreview ?? currentTime
        let target = max(0, min(current + seconds, duration > 0 ? duration : current + seconds))
        activeSeekPreview = target
        
        // NO AUTO EXECUTE - Wait for finalizeSeek()
    }
    
    func finalizeSeek() {
        guard accumulatedSeek != 0 else { return }
        
        let targetTime = currentTime + accumulatedSeek
        let finalTime = max(0, min(targetTime, duration))
        
        service.setTime(finalTime)
        
        // Reset
        accumulatedSeek = 0
        activeSeekPreview = nil
        isSeeking = false
    }
    
    func setVolume(_ vol: Float) {
        let clampedVolume = max(0, min(100, vol))
        volume = clampedVolume
        isMuted = clampedVolume == 0
        if clampedVolume > 0 {
            lastNonZeroVolume = clampedVolume
        }

        let safeVol = Int(clampedVolume.rounded())
        service.setVolume(safeVol)
    }
    
    func toggleMute() {
        if isMuted || volume == 0 {
            let restoredVolume = max(lastNonZeroVolume, 1)
            volume = restoredVolume
            isMuted = false
            service.setVolume(Int(restoredVolume.rounded()))
        } else {
            lastNonZeroVolume = max(volume, 1)
            volume = 0
            isMuted = true
            service.setVolume(0)
        }
    }
    
    func setSpeed(_ speed: Float) {
        playbackSpeed = speed
        showTemporaryMessage("⚡ \(speed)x")
    }
    
    func startCastDiscovery() {
        service.startCastDiscovery()
    }
    
    func stopCastDiscovery() {
        service.stopCastDiscovery()
    }
    
    func connectCastDevice(id: String) {
        service.connectCastDevice(id: id)
    }
    
    func disconnectCastDevice() {
        service.disconnectCastDevice()
    }
    
    // MARK: - Track Selection
    func selectAudioTrack(_ trackId: Int32) {
        service.selectAudioTrack(index: Int(trackId))
        currentAudioTrackId = trackId
        if let sid = playbackStreamId, trackId >= 0 {
            UserDefaults.standard.set(Int(trackId), forKey: "audioTrack_\(sid)")
        }
    }
    
    func selectSubtitleTrack(_ trackId: Int32) {
        if trackId == -1 {
            // Disable subtitles
            service.selectSubtitleTrack(index: -1)
        } else {
            service.selectSubtitleTrack(index: Int(trackId))
        }
        currentSubtitleTrackId = trackId
        if let sid = playbackStreamId {
            UserDefaults.standard.set(Int(trackId), forKey: "subtitleTrack_\(sid)")
        }
    }
    
    private func applyInitialTrackPreferencesIfNeeded() {
        guard !didApplyInitialTrackPreferences else { return }
        // Ensure tracks are actually loaded
        guard !audioTracks.isEmpty || !subtitleTracks.isEmpty else { return }
        didApplyInitialTrackPreferences = true
        
        if let sid = playbackStreamId {
            // Apply Audio Preference
            if UserDefaults.standard.object(forKey: "audioTrack_\(sid)") != nil {
                let savedAudio = Int32(UserDefaults.standard.integer(forKey: "audioTrack_\(sid)"))
                if savedAudio >= 0 && audioTracks.contains(where: { $0.id == savedAudio }) {
                    selectAudioTrack(savedAudio)
                }
            }
            
            // Apply Subtitle Preference
            if UserDefaults.standard.object(forKey: "subtitleTrack_\(sid)") != nil {
                let savedSub = Int32(UserDefaults.standard.integer(forKey: "subtitleTrack_\(sid)"))
                if savedSub >= -1 && (savedSub == -1 || subtitleTracks.contains(where: { $0.id == savedSub })) {
                    selectSubtitleTrack(savedSub)
                }
            } else if !isLiveStreamMode {
                // Feature request: Subtitles OFF by default for VODs if NO preference exists.
                selectSubtitleTrack(-1)
            }
        } else if !isLiveStreamMode {
            // If we don't know the stream ID, but it's VOD, default to OFF.
            selectSubtitleTrack(-1)
        }
    }
    
    func refreshTracks() {
        service.scanTracks()
    }
    
    // MARK: - EPG
    func loadEPG(streamId: Int, credentials: XtreamCredentials) {
        currentStreamId = streamId
        Task { @MainActor in
            EPGCacheManager.shared.loadEPG(for: streamId, credentials: credentials)
            
            // Wait a bit for EPG to load
            try? await Task.sleep(nanoseconds: 500_000_000)
            
            if let cached = EPGCacheManager.shared.cache[streamId] {
                self.currentProgram = cached.0
                self.nextProgram = cached.1
            }
            // Load Full Daily List
            self.dailyEPG = EPGCacheManager.shared.getDailyPrograms(for: streamId)
        }
    }
    
    // MARK: - Helpers
    private func resetState() {
        isPlaying = false
        state = .idle
        lastProgressTickAt = .distantPast
        progress = 0
        currentTime = 0
        duration = 0
        currentTimeText = "00:00"
        totalTimeText = "00:00"
        statusMessage = ""
        isBuffering = false
        errorMessage = nil
        audioTracks = []
        subtitleTracks = []
    }
    
    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && !seconds.isNaN else { return "00:00" }
        let s = Int(seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, sec)
        } else {
            return String(format: "%02d:%02d", m, sec)
        }
    }
    
    private func showTemporaryMessage(_ message: String) {
        statusMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if statusMessage == message {
                statusMessage = ""
            }
        }
    }
}
