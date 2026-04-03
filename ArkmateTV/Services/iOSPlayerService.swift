import Foundation
import AVFoundation
import Combine
import UIKit
import MobileVLCKit
import ObjectiveC.runtime
#if canImport(AVFAudio)
import AVFAudio
#endif

struct PlaybackCastDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let type: String
}

private enum IOSPlaybackMode {
    case live
    case vod
}

private struct LiveVideoWatchdogState {
    var playbackStartedAt: Date = .distantPast
    var lastPlaybackProgressAt: Date = .distantPast
    var lastVideoProgressAt: Date = .distantPast
    var lastObservedTime: Double = 0
    var lastDisplayedPictures: Int = -1
    var lastDecodedVideo: Int = -1
    var recoveryAttemptCount: Int = 0
    var lastRecoveryAt: Date = .distantPast

    mutating func resetForNewPlayback(startedAt: Date = Date(), resetRecoveryCount: Bool) {
        playbackStartedAt = startedAt
        lastPlaybackProgressAt = startedAt
        lastVideoProgressAt = .distantPast
        lastObservedTime = 0
        lastDisplayedPictures = -1
        lastDecodedVideo = -1
        if resetRecoveryCount {
            recoveryAttemptCount = 0
            lastRecoveryAt = .distantPast
        }
    }

    mutating func clear() {
        self = LiveVideoWatchdogState()
    }
}

/// Compatibility facade used by existing iOS views/view-models.
/// Legacy behavior is locked to VLC playback.
@MainActor
final class iOSPlayerService: NSObject, ObservableObject {
    static let shared = iOSPlayerService()

    // MARK: - Publishers
    @Published var isPlaying: Bool = false
    @Published var duration: Double = 0
    @Published var time: Double = 0
    @Published var bufferProgress: Float = 0
    @Published var isBuffering: Bool = false
    @Published var errorMsg: String?
    @Published var videoResolution: String = ""
    @Published var playbackSpeed: Float = 1.0

    // Tracks
    @Published var audioTracks: [String] = []
    @Published var subtitleTracks: [String] = []
    @Published var currentAudioIndex: Int = -1
    @Published var currentSubtitleIndex: Int = -1

    // Cast / Renderer
    @Published var castDevices: [PlaybackCastDevice] = []
    @Published var isSearchingCastDevices: Bool = false
    @Published var activeCastDeviceName: String?

    @Published private(set) var currentBackend: PlayerBackend = .vlc
    @Published private(set) var activeVideoSurface: VideoSurface = .main

    enum PlayerBackend {
        case vlc
        case avPlayer
    }

    enum VideoSurface {
        case main
        case preview
    }

    // MARK: - Private Properties
    private let mediaPlayer = VLCMediaPlayer(options: VLCPlaybackOptions.globalLibraryOptions)
    private let externalAirPlayPlayer = AVPlayer()
    private let stableDrawableView = UIView(frame: .zero)
    private var externalAirPlayItemStatusObserver: NSKeyValueObservation?
    private var externalAirPlayTimeControlObserver: NSKeyValueObservation?
    private var externalAirPlayEndObserver: NSObjectProtocol?
    private var preferredVideoGravity: AVLayerVideoGravity = .resizeAspect
    private weak var mainVideoView: UIView?
    private weak var previewVideoView: UIView?

    private var vlcDiscoverers: [VLCRendererDiscoverer] = []
    private var rendererItemsByID: [String: VLCRendererItem] = [:]
    private var selectedRendererID: String?

    private var mappedAudioTrackIDs: [Int32] = []
    private var mappedSubtitleTrackIDs: [Int32] = []

    private var lastLoadedURL: URL?
    private var lastLoadedStreamName: String?
    private var currentMode: IOSPlaybackMode = .vod
    private var lastSurfaceRecoveryAt: Date = .distantPast
    private var pendingSurfaceSafetyWorkItem: DispatchWorkItem?
    private var surfaceRecoveryToken: Int = 0
    private var wasAirPlayRouteActive = false
    private var pendingAirPlayFallbackURLs: [URL] = []
    private var pendingAirPlayResumeTime: Double?
    private var airPlayActivationTask: Task<Void, Never>?
    private var vlcAspectRatioPointer: UnsafeMutablePointer<Int8>?
    private var vlcCropGeometryPointer: UnsafeMutablePointer<Int8>?
    private var forceSoftwareDecodeForCurrentStream = false
    private var liveVideoWatchdog = LiveVideoWatchdogState()

    private var stateTimer: Timer?
    private static var didInstallLayerWorkaround = false

    // MARK: - Public accessors used by current UI code
    var avPlayer: AVPlayer? {
        externalAirPlayPlayer
    }

    var mediaPlayerInstance: VLCMediaPlayer {
        mediaPlayer
    }

    private var vlcPlayer: VLCMediaPlayer {
        mediaPlayer
    }

    private override init() {
        super.init()
        installVLCMainThreadLayerWorkaroundIfNeeded()
        mediaPlayer.delegate = self
        stableDrawableView.backgroundColor = .black
        stableDrawableView.clipsToBounds = true
        stableDrawableView.isOpaque = true
        stableDrawableView.layer.masksToBounds = true
        applyVideoGravity(to: stableDrawableView)
        mediaPlayer.drawable = stableDrawableView
        configureExternalAirPlayPlayer()
        configureAudioSession()
        setupBackgroundObservers()
        startStateTimer()
        updateTrackBindings()

        debugLog("🔧 VLC player service ready")
        debugLog("🧩 [VLC] library options: \(VLCPlaybackOptions.globalLibraryOptions)")
    }

    deinit {
        stateTimer?.invalidate()
        vlcDiscoverers.forEach { discoverer in
            discoverer.stop()
            discoverer.delegate = nil
        }
        vlcDiscoverers.removeAll()
        externalAirPlayItemStatusObserver?.invalidate()
        externalAirPlayTimeControlObserver?.invalidate()
        if let externalAirPlayEndObserver {
            NotificationCenter.default.removeObserver(externalAirPlayEndObserver)
        }
        airPlayActivationTask?.cancel()
        if let vlcAspectRatioPointer {
            free(vlcAspectRatioPointer)
            self.vlcAspectRatioPointer = nil
        }
        if let vlcCropGeometryPointer {
            free(vlcCropGeometryPointer)
            self.vlcCropGeometryPointer = nil
        }
        NotificationCenter.default.removeObserver(self)
    }

    private func setupBackgroundObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioRouteChanged(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc
    private func handleDidBecomeActive() {
        if currentBackend == .avPlayer {
            if externalAirPlayPlayer.currentItem != nil, externalAirPlayPlayer.rate == 0 {
                externalAirPlayPlayer.play()
            }
            return
        }

        guard currentBackend == .vlc, vlcPlayer.isPlaying else { return }

        // VLCKit may keep audio but freeze video after foreground transitions.
        attachActiveSurfaceIfPossible(forceRebind: true)
        vlcPlayer.pause()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.attachActiveSurfaceIfPossible(forceRebind: true)
            self?.vlcPlayer.play()
        }
    }

    @objc
    private func handleDidEnterBackground() {
        guard currentBackend == .vlc else { return }
        vlcPlayer.pause()
        isPlaying = false
    }

    @objc
    private func handleAudioRouteChanged(_ notification: Notification) {
        _ = notification

        let session = AVAudioSession.sharedInstance()
        let isAirPlayActive = session.currentRoute.outputs.contains { $0.portType == .airPlay }
        guard isAirPlayActive != wasAirPlayRouteActive else { return }
        wasAirPlayRouteActive = isAirPlayActive

        guard let url = lastLoadedURL else { return }
        let resumeTime = currentMode == .live ? 0 : max(0, time)

        if isAirPlayActive {
            if startExternalAirPlayPlayback(url: url, resumeTime: resumeTime) {
                debugLog("📡 [AirPlay] Route active, switched to AVPlayer external playback")
                return
            }

            debugLog("⚠️ [AirPlay] Route active but stream is not eligible for native external playback, keeping VLC")
            if currentBackend == .vlc {
                playURL(url)
            }
            return
        }

        stopExternalAirPlayPlayback()
        debugLog("📱 [AirPlay] Route inactive, rebinding local video surface")
        attachActiveSurfaceIfPossible(forceRebind: true)
        playURL(url)
        if currentMode != .live && resumeTime > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.setTime(resumeTime)
            }
        } else if currentMode == .live && !vlcPlayer.isPlaying {
            vlcPlayer.play()
        }
    }

    // MARK: - Routing
    func configureBackend(isLive: Bool) {
        currentMode = isLive ? .live : .vod
        currentBackend = .vlc
        if !isLive {
            liveVideoWatchdog.clear()
        }
    }

    // MARK: - View Attachment
    @discardableResult
    func attachView(_ view: UIView, surface: VideoSurface = .main) -> Bool {
        guard currentBackend == .vlc else { return false }
        installVLCMainThreadLayerWorkaroundIfNeeded()
        storeSurfaceView(view, for: surface)

        view.backgroundColor = .black
        view.clipsToBounds = true
        view.layer.masksToBounds = true

        guard surface == activeVideoSurface else {
            return false
        }

        mountStableDrawable(in: view)

        if vlcPlayer.drawable as? UIView !== stableDrawableView {
            debugLog("📺 Attaching stable drawable to VLC [\(surface)]")
            vlcPlayer.drawable = stableDrawableView
        }
        return true
    }

    func detachViewIfNeeded(_ view: UIView) {
        guard currentBackend == .vlc else { return }

        if mainVideoView === view {
            mainVideoView = nil
        }
        if previewVideoView === view {
            previewVideoView = nil
        }

        if stableDrawableView.superview === view {
            stableDrawableView.removeFromSuperview()
        }
    }

    // Alias for iOSVideoView
    @discardableResult
    func attachVideoView(_ view: UIView, surface: VideoSurface = .main) -> Bool {
        attachView(view, surface: surface)
    }

    @discardableResult
    func setupVideoView(_ view: UIView, surface: VideoSurface = .main) -> Bool {
        attachView(view, surface: surface)
    }

    func setActiveVideoSurface(_ surface: VideoSurface) {
        guard activeVideoSurface != surface else {
            attachActiveSurfaceIfPossible(forceRebind: true)
            return
        }
        activeVideoSurface = surface
        attachActiveSurfaceIfPossible(forceRebind: true)
    }

    /// Clears current VLC drawable before switching between preview/main surfaces.
    func prepareForVideoSurfaceSwitch() {
        guard currentBackend == .vlc else { return }
        stableDrawableView.removeFromSuperview()
    }

    func rebindDrawableOnLayoutIfNeeded(for view: UIView, surface: VideoSurface) {
        guard currentBackend == .vlc else { return }
        guard surface == activeVideoSurface else { return }
        guard stableDrawableView.superview === view else { return }

        stableDrawableView.frame = view.bounds
        if vlcPlayer.drawable as? UIView !== stableDrawableView {
            vlcPlayer.drawable = stableDrawableView
            return
        }

        vlcPlayer.drawable = nil
        vlcPlayer.drawable = stableDrawableView
    }

    /// Forces VLC to refresh video output after drawable handoff.
    /// Prevents "audio continues but screen stays black" on some physical devices.
    func refreshVideoOutputAfterSurfaceSwitch() {
        guard currentBackend == .vlc else { return }
        guard shouldRunSurfaceRecovery() else { return }

        attachActiveSurfaceIfPossible(forceRebind: true)
        if !vlcPlayer.isPlaying && currentMode == .live {
            vlcPlayer.play()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            self?.attachActiveSurfaceIfPossible(forceRebind: true)
        }

        pendingSurfaceSafetyWorkItem?.cancel()
        let safetyWork = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.currentBackend == .vlc else { return }
            guard self.activeVideoSurface == .main else { return }
            guard self.vlcPlayer.videoSize == .zero, let url = self.lastLoadedURL else { return }

            let resumeTime = self.currentMode == .live ? 0 : max(0, self.time)
            self.playURL(url)
            if self.currentMode != .live && resumeTime > 0 {
                self.setTime(resumeTime)
            }
        }
        pendingSurfaceSafetyWorkItem = safetyWork

        // Safety net: if video surface still does not recover, reopen stream.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: safetyWork)
    }

    /// Reopens current stream after surface handoff to force a clean video render chain.
    /// This is used to recover from "audio continues but video is black" after mini/fullscreen transitions.
    func recoverPlaybackAfterSurfaceSwitch() {
        guard currentBackend == .vlc, let url = lastLoadedURL else { return }
        guard shouldRunSurfaceRecovery() else { return }

        let wasPlaying = vlcPlayer.isPlaying
        let resumeTime = currentMode == .live ? 0 : max(0, time)
        let shouldRestoreTime = currentMode != .live && resumeTime > 0
        let streamName = (lastLoadedStreamName ?? url.lastPathComponent).lowercased()
        let isHEVCStream = streamName.contains("hevc")
        let isHighBitrateProfile = streamName.contains("uhd") || streamName.contains("fhd")
        let shouldAttemptRestart = wasPlaying || currentMode == .live

        attachActiveSurfaceIfPossible(forceRebind: true)
        guard shouldAttemptRestart else {
            return
        }

        if !vlcPlayer.isPlaying {
            vlcPlayer.play()
        }

        pendingSurfaceSafetyWorkItem?.cancel()
        surfaceRecoveryToken += 1
        let token = surfaceRecoveryToken

        // Validation pass: live streams can report zero size briefly while decode pipeline warms up.
        let verifyDelay: TimeInterval = currentMode == .live ? 2.2 : ((isHEVCStream || isHighBitrateProfile) ? 1.2 : 0.8)
        let verifyWork = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.surfaceRecoveryToken == token else { return }
            guard self.currentBackend == .vlc else { return }
            guard self.activeVideoSurface == .main else { return }

            let livePlayingWithoutVideoSize = self.currentMode == .live && self.vlcPlayer.isPlaying && self.vlcPlayer.videoSize == .zero
            let needsRetry = !livePlayingWithoutVideoSize && (self.vlcPlayer.videoSize == .zero || !self.vlcPlayer.isPlaying)
            guard needsRetry else { return }

            debugLog("🛠️ [VLC] Surface recovery retry (needsRetry=\(needsRetry), hevc=\(isHEVCStream), highProfile=\(isHighBitrateProfile))")
            self.playURL(url)
            if shouldRestoreTime {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self else { return }
                    guard self.surfaceRecoveryToken == token else { return }
                    self.setTime(resumeTime)
                }
            }
        }
        pendingSurfaceSafetyWorkItem = verifyWork
        DispatchQueue.main.asyncAfter(deadline: .now() + verifyDelay, execute: verifyWork)
    }

    // MARK: - Playback Control
    func load(url: URL, streamName: String? = nil) {
        lastLoadedURL = url
        lastLoadedStreamName = streamName
        forceSoftwareDecodeForCurrentStream = false
        resetLiveVideoWatchdog(resetRecoveryCount: true)
        errorMsg = nil
        duration = 0
        time = 0
        bufferProgress = 0

        if isAirPlayRouteCurrentlyActive(), startExternalAirPlayPlayback(url: url, resumeTime: nil) {
            return
        }

        playURL(url)
    }

    func play() {
        if currentBackend == .avPlayer {
            externalAirPlayPlayer.play()
            isPlaying = true
            return
        }

        if vlcPlayer.media == nil, let url = lastLoadedURL {
            playURL(url)
            return
        }
        vlcPlayer.play()
    }

    func pause() {
        if currentBackend == .avPlayer {
            externalAirPlayPlayer.pause()
            isPlaying = false
            return
        }
        vlcPlayer.pause()
    }

    func stopAndReleaseVideoOutput() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.stopAndReleaseVideoOutput()
            }
            return
        }

        stopExternalAirPlayPlayback()
        vlcPlayer.stop()
        vlcPlayer.drawable = nil
        stableDrawableView.removeFromSuperview()
        mainVideoView = nil
        previewVideoView = nil
        forceSoftwareDecodeForCurrentStream = false
        liveVideoWatchdog.clear()
        isPlaying = false
        isBuffering = false
    }

    func setTime(_ seconds: Double) {
        guard currentMode != .live else { return }

        let safeSeconds = max(0, seconds)
        if currentBackend == .avPlayer {
            let target = CMTime(seconds: safeSeconds, preferredTimescale: 600)
            externalAirPlayPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            return
        }
        if duration > 0 {
            let progress = Float(min(safeSeconds / duration, 1.0))
            vlcPlayer.position = progress
        } else {
            vlcPlayer.time = VLCTime(int: Int32(safeSeconds * 1000))
        }
    }

    func setVolume(_ volume: Int) {
        let safeVolume = max(0, min(100, volume))
        if currentBackend == .avPlayer {
            externalAirPlayPlayer.volume = Float(safeVolume) / 100.0
            externalAirPlayPlayer.isMuted = (safeVolume == 0)
            return
        }
        vlcPlayer.audio?.volume = Int32(safeVolume)
        vlcPlayer.audio?.isMuted = (safeVolume == 0)
    }

    func setPlaybackSpeed(_ speed: Float) {
        let clamped = max(0.5, min(2.0, speed))
        playbackSpeed = clamped
        if currentBackend == .avPlayer {
            if externalAirPlayPlayer.timeControlStatus == .playing || externalAirPlayPlayer.rate > 0 {
                externalAirPlayPlayer.rate = clamped
            }
            return
        }
        vlcPlayer.rate = clamped
    }

    func reattachCurrentDrawableIfNeeded() {
        guard let view = vlcPlayer.drawable as? UIView else { return }
        let reattach = { [weak self, weak view] in
            guard let self, let view else { return }
            self.vlcPlayer.drawable = nil
            self.vlcPlayer.drawable = view
        }

        if Thread.isMainThread {
            reattach()
        } else {
            DispatchQueue.main.async {
                reattach()
            }
        }
    }

    func setVideoGravity(_ gravity: AVLayerVideoGravity) {
        preferredVideoGravity = gravity

        applyVideoGravity(to: stableDrawableView)
        if let mainVideoView {
            applyVideoGravity(to: mainVideoView)
        }
        if let previewVideoView {
            applyVideoGravity(to: previewVideoView)
        }
        applyVLCGeometryForCurrentAspect()
        attachActiveSurfaceIfPossible(forceRebind: true)
    }

    // MARK: - Cast / DLNA
    func startCastDiscovery() {
        stopCastDiscovery()
        castDevices = []
        rendererItemsByID = [:]
        isSearchingCastDevices = true

        guard let descriptions = VLCRendererDiscoverer.list(), !descriptions.isEmpty else {
            isSearchingCastDevices = false
            errorMsg = "Cast cihazları bulunamadı"
            return
        }

        var startedDiscoverer = false
        for description in descriptions {
            guard let discoverer = VLCRendererDiscoverer(name: description.name) else { continue }
            discoverer.delegate = self
            if discoverer.start() {
                startedDiscoverer = true
                vlcDiscoverers.append(discoverer)
                for item in discoverer.renderers {
                    upsertRendererItem(item)
                }
            }
        }

        if !startedDiscoverer {
            isSearchingCastDevices = false
            errorMsg = "Cast taraması başlatılamadı"
        }
    }

    func stopCastDiscovery() {
        vlcDiscoverers.forEach { discoverer in
            discoverer.stop()
            discoverer.delegate = nil
        }
        vlcDiscoverers.removeAll()
        isSearchingCastDevices = false
    }

    func connectCastDevice(id: String) {
        guard rendererItemsByID[id] != nil else { return }

        selectedRendererID = id
        activeCastDeviceName = rendererItemsByID[id]?.name
        restartPlaybackForRendererChange()
    }

    func disconnectCastDevice() {
        selectedRendererID = nil
        activeCastDeviceName = nil
        restartPlaybackForRendererChange()
    }

    // MARK: - Track Management
    func scanTracks() {
        updateTrackBindings()
    }

    func selectAudioTrack(index: Int) {
        guard index >= 0, index < mappedAudioTrackIDs.count else { return }
        vlcPlayer.currentAudioTrackIndex = mappedAudioTrackIDs[index]
        currentAudioIndex = index
    }

    func selectSubtitleTrack(index: Int) {
        if index == -1 {
            vlcPlayer.currentVideoSubTitleIndex = -1
            currentSubtitleIndex = -1
            return
        }

        guard index >= 0, index < mappedSubtitleTrackIDs.count else { return }
        vlcPlayer.currentVideoSubTitleIndex = mappedSubtitleTrackIDs[index]
        currentSubtitleIndex = index
    }

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .moviePlayback,
                options: []
            )
            try session.setActive(true, options: [])
        } catch {
            debugLog("⚠️ Audio session configuration failed: \(error.localizedDescription)")
        }
        #endif
    }

    private func configureExternalAirPlayPlayer() {
        externalAirPlayPlayer.allowsExternalPlayback = true
        externalAirPlayPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
        externalAirPlayPlayer.automaticallyWaitsToMinimizeStalling = true
        externalAirPlayPlayer.volume = 1.0
        if #available(iOS 13.0, *) {
            externalAirPlayPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        }
        externalAirPlayTimeControlObserver = externalAirPlayPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.currentBackend == .avPlayer else { return }
                switch player.timeControlStatus {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                    self.errorMsg = nil
                    debugLog("📡 [AirPlay] AVPlayer waiting to play at specified rate")
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                    self.errorMsg = nil
                    debugLog("📡 [AirPlay] AVPlayer external playback started")
                case .paused:
                    self.isPlaying = false
                @unknown default:
                    break
                }
            }
        }
    }

    private func makeExternalAirPlayAsset(for url: URL) -> AVURLAsset {
        var options: [String: Any] = [
            "AVURLAssetHTTPHeaderFieldsKey": NetworkManager.shared.defaultIPTVHTTPHeaders()
        ]

        if currentMode == .live {
            options[AVURLAssetPreferPreciseDurationAndTimingKey] = false
        }

        return AVURLAsset(url: url, options: options)
    }

    private func prepareExternalAirPlayItem(for candidateURL: URL) async -> AVPlayerItem? {
        let asset = makeExternalAirPlayAsset(for: candidateURL)

        do {
            let isPlayable = try await loadIsPlayable(for: asset)
            guard !Task.isCancelled else { return nil }
            guard isPlayable else {
                debugLog("⚠️ [AirPlay] Candidate is not playable: \(candidateURL.absoluteString)")
                return nil
            }

            debugLog("✅ [AirPlay] Candidate validated: \(candidateURL.absoluteString)")
            return AVPlayerItem(asset: asset)
        } catch {
            guard !Task.isCancelled else { return nil }
            debugLog("⚠️ [AirPlay] Candidate validation failed: \(candidateURL.absoluteString) error=\(error.localizedDescription)")
            return nil
        }
    }

    private func loadIsPlayable(for asset: AVURLAsset) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            let key = "playable"
            asset.loadValuesAsynchronously(forKeys: [key]) {
                var error: NSError?
                let status = asset.statusOfValue(forKey: key, error: &error)

                switch status {
                case .loaded:
                    continuation.resume(returning: asset.isPlayable)
                case .failed, .cancelled:
                    continuation.resume(throwing: error ?? NSError(domain: "AirPlayAssetValidation", code: -1, userInfo: [
                        NSLocalizedDescriptionKey: "Native AirPlay asset validation failed"
                    ]))
                default:
                    continuation.resume(returning: asset.isPlayable)
                }
            }
        }
    }

    private func activateExternalAirPlayPlayback(
        originalURL: URL,
        candidateURLs: [URL],
        resumeTime: Double?
    ) async {
        pendingAirPlayResumeTime = resumeTime

        for (index, candidateURL) in candidateURLs.enumerated() {
            guard !Task.isCancelled else { return }
            debugLog("📡 [AirPlay] Validating candidate \(index + 1)/\(candidateURLs.count): \(candidateURL.absoluteString)")

            if let item = await prepareExternalAirPlayItem(for: candidateURL) {
                guard !Task.isCancelled else { return }
                pendingAirPlayFallbackURLs = Array(candidateURLs.dropFirst(index + 1))
                startExternalAirPlayPlaybackItem(
                    item: item,
                    candidateURL: candidateURL,
                    originalURL: originalURL,
                    resumeTime: resumeTime
                )
                return
            }
        }

        guard !Task.isCancelled else { return }
        pendingAirPlayFallbackURLs.removeAll()
        pendingAirPlayResumeTime = nil
        errorMsg = "AirPlay için uygun yayın bulunamadı"
        isBuffering = false
        debugLog("❌ [AirPlay] No validated candidate available, returning to local playback")
        playURL(originalURL)
    }

    // MARK: - Helpers
    private func startStateTimer() {
        stateTimer?.invalidate()
        stateTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateState()
            }
        }
    }

    private func shouldRunSurfaceRecovery(minInterval: TimeInterval = 1.0) -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastSurfaceRecoveryAt) < minInterval {
            return false
        }
        lastSurfaceRecoveryAt = now
        return true
    }

    private func resetLiveVideoWatchdog(resetRecoveryCount: Bool) {
        guard currentMode == .live else {
            liveVideoWatchdog.clear()
            return
        }
        liveVideoWatchdog.resetForNewPlayback(resetRecoveryCount: resetRecoveryCount)
    }

    private func shouldForceSoftwareDecode(for url: URL, normalizedStreamName: String) -> Bool {
        if forceSoftwareDecodeForCurrentStream {
            return true
        }

        let normalizedURL = url.absoluteString.lowercased()
        let highComplexityHints = ["hevc", "h265", "h.265", "x265", "uhd", "2160", "4k", "50fps", "60fps", "10bit"]
        if highComplexityHints.contains(where: {
            normalizedStreamName.contains($0) || normalizedURL.contains($0)
        }) {
            return true
        }

        let liveTransportStream = currentMode == .live && (url.pathExtension.lowercased() == "ts" || normalizedURL.contains("/live/"))
        let fullHDHints = ["fhd", "1080", "1080p"]
        if liveTransportStream && fullHDHints.contains(where: {
            normalizedStreamName.contains($0) || normalizedURL.contains($0)
        }) {
            return true
        }

        return false
    }

    private func monitorLiveVideoHealth(currentTime: Double, videoSize: CGSize) {
        guard currentBackend == .vlc, currentMode == .live, let url = lastLoadedURL else { return }
        guard vlcPlayer.media != nil, vlcPlayer.isPlaying, !isBuffering else { return }

        let now = Date()
        if liveVideoWatchdog.playbackStartedAt == .distantPast {
            liveVideoWatchdog.resetForNewPlayback(startedAt: now, resetRecoveryCount: false)
        }

        if currentTime > liveVideoWatchdog.lastObservedTime + 0.15 {
            liveVideoWatchdog.lastPlaybackProgressAt = now
            liveVideoWatchdog.lastObservedTime = currentTime
        } else {
            liveVideoWatchdog.lastObservedTime = max(liveVideoWatchdog.lastObservedTime, currentTime)
        }

        let stats = vlcPlayer.media?.statistics
        let displayedPictures = Int(stats?.displayedPictures ?? -1)
        let decodedVideo = Int(stats?.decodedVideo ?? -1)
        let hasUsableVideoOutput = videoSize != .zero && vlcPlayer.hasVideoOut

        if displayedPictures > liveVideoWatchdog.lastDisplayedPictures {
            liveVideoWatchdog.lastVideoProgressAt = now
        } else if liveVideoWatchdog.lastDisplayedPictures < 0, hasUsableVideoOutput, decodedVideo > 0 {
            liveVideoWatchdog.lastVideoProgressAt = now
        }

        liveVideoWatchdog.lastDisplayedPictures = max(liveVideoWatchdog.lastDisplayedPictures, displayedPictures)
        liveVideoWatchdog.lastDecodedVideo = max(liveVideoWatchdog.lastDecodedVideo, decodedVideo)

        let warmupElapsed = now.timeIntervalSince(liveVideoWatchdog.playbackStartedAt)
        let playbackStillAdvancing = now.timeIntervalSince(liveVideoWatchdog.lastPlaybackProgressAt) < 1.2
        let videoIsStaleTooLong: Bool
        if liveVideoWatchdog.lastVideoProgressAt == .distantPast {
            videoIsStaleTooLong = warmupElapsed > 5.0
        } else {
            videoIsStaleTooLong = now.timeIntervalSince(liveVideoWatchdog.lastVideoProgressAt) > 3.0
        }

        let recoveryCooldownPassed = now.timeIntervalSince(liveVideoWatchdog.lastRecoveryAt) > 6.0
        let canAttemptRecovery = liveVideoWatchdog.recoveryAttemptCount < 2 && recoveryCooldownPassed
        guard warmupElapsed > 4.0, playbackStillAdvancing, videoIsStaleTooLong, canAttemptRecovery else { return }

        liveVideoWatchdog.recoveryAttemptCount += 1
        liveVideoWatchdog.lastRecoveryAt = now

        let switchesToSoftwareDecode = !forceSoftwareDecodeForCurrentStream
        if switchesToSoftwareDecode {
            forceSoftwareDecodeForCurrentStream = true
        }

        debugLog(
            "🛠️ [VLC] Live stall detected " +
            "time=\(String(format: "%.2f", currentTime)) " +
            "displayed=\(displayedPictures) decoded=\(decodedVideo) " +
            "hasVideoOut=\(hasUsableVideoOutput) " +
            "recovery=\(switchesToSoftwareDecode ? "software-decode" : "reopen")"
        )

        liveVideoWatchdog.resetForNewPlayback(startedAt: now, resetRecoveryCount: false)
        playURL(url)
    }

    private func playURL(_ url: URL) {
        let runOnMain = { [weak self] in
            guard let self else { return }

            self.stopExternalAirPlayPlayback()
            self.currentBackend = .vlc
            self.installVLCMainThreadLayerWorkaroundIfNeeded()

            self.vlcPlayer.stop()

            let media = VLCMedia(url: url)
            let debugStreamName: String = {
                let explicitName = self.lastLoadedStreamName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !explicitName.isEmpty { return explicitName }
                return url.lastPathComponent
            }()
            let normalizedName = debugStreamName.lowercased()
            let containsHEVC = normalizedName.contains("hevc")
            let containsUHD = normalizedName.contains("uhd")
            let containsFHD = normalizedName.contains("fhd")
            let isLiveTransportStream = self.currentMode == .live && (url.pathExtension.lowercased() == "ts" || url.absoluteString.lowercased().contains("/live/"))
            let baseCaching = self.currentMode == .live ? 2000 : 3000
            var optionStrings = self.currentMode == .live
                ? VLCPlaybackOptions.liveMediaOptionStrings(networkCaching: baseCaching)
                : VLCPlaybackOptions.safeMediaOptionStrings(networkCaching: baseCaching)
            let forceSoftwareDecode = self.shouldForceSoftwareDecode(for: url, normalizedStreamName: normalizedName)
            if forceSoftwareDecode {
                optionStrings.append(contentsOf: VLCPlaybackOptions.softwareDecodeOptionStrings())
            }

            let hwMode: String = {
                if !forceSoftwareDecode { return "auto" }
                return self.forceSoftwareDecodeForCurrentStream ? "software-stall-recovery" : "software-profile"
            }()
            debugLog("🎬 [VLC] stream=\"\(debugStreamName)\" containsHEVC=\(containsHEVC) containsUHD=\(containsUHD) containsFHD=\(containsFHD) liveTS=\(isLiveTransportStream) hwDecodeMode=\(hwMode)")
            debugLog("🧩 [VLC] applying media options: \(optionStrings)")
            optionStrings.forEach { media.addOption($0) }

            self.vlcPlayer.media = media
            self.applySelectedRenderer()
            self.attachActiveSurfaceIfPossible(forceRebind: true)
            self.applyVLCGeometryForCurrentAspect()

            self.vlcPlayer.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.installVLCMainThreadLayerWorkaroundIfNeeded()
                self?.attachActiveSurfaceIfPossible(forceRebind: true)
                self?.applyVLCGeometryForCurrentAspect()
            }

            self.isBuffering = true
            self.resetLiveVideoWatchdog(resetRecoveryCount: false)
            self.updateTrackBindings()
        }

        if Thread.isMainThread {
            runOnMain()
        } else {
            DispatchQueue.main.async {
                runOnMain()
            }
        }
    }

    private func isAirPlayRouteCurrentlyActive() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }

    private func supportsNativeAirPlayPlayback(for url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private func preferredAirPlayCandidateURLs(for url: URL) -> [URL] {
        guard supportsNativeAirPlayPlayback(for: url) else { return [] }

        var candidates: [URL] = []
        func appendCandidate(_ candidate: URL?) {
            guard let candidate, supportsNativeAirPlayPlayback(for: candidate) else { return }
            guard !candidates.contains(candidate) else { return }
            candidates.append(candidate)
        }

        let lowercasedURL = url.absoluteString.lowercased()
        if currentMode == .live {
            if url.pathExtension.lowercased() == "ts" || lowercasedURL.contains("/live/") {
                appendCandidate(url.deletingPathExtension().appendingPathExtension("m3u8"))
            }
            appendCandidate(url)
            return candidates
        }

        appendCandidate(url)
        return candidates
    }

    private func startExternalAirPlayPlaybackItem(item: AVPlayerItem, candidateURL: URL, originalURL: URL, resumeTime: Double?) {
        airPlayActivationTask?.cancel()
        airPlayActivationTask = nil
        externalAirPlayPlayer.pause()
        externalAirPlayPlayer.replaceCurrentItem(with: nil)

        observeExternalAirPlayItem(item, candidateURL: candidateURL, originalURL: originalURL)
        externalAirPlayPlayer.replaceCurrentItem(with: item)
        externalAirPlayPlayer.allowsExternalPlayback = true
        externalAirPlayPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
        currentBackend = .avPlayer
        externalAirPlayPlayer.play()
        if playbackSpeed != 1.0 {
            externalAirPlayPlayer.rate = playbackSpeed
        }

        if let resumeTime, currentMode != .live, resumeTime > 0 {
            let target = CMTime(seconds: resumeTime, preferredTimescale: 600)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self else { return }
                guard self.currentBackend == .avPlayer else { return }
                self.externalAirPlayPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
    }

    @discardableResult
    private func startExternalAirPlayPlayback(url: URL, resumeTime: Double?) -> Bool {
        let candidateURLs = preferredAirPlayCandidateURLs(for: url)
        guard !candidateURLs.isEmpty else {
            return false
        }

        airPlayActivationTask?.cancel()
        vlcPlayer.pause()
        isBuffering = true
        errorMsg = nil
        pendingAirPlayFallbackURLs.removeAll()
        pendingAirPlayResumeTime = resumeTime
        airPlayActivationTask = Task { [weak self] in
            await self?.activateExternalAirPlayPlayback(
                originalURL: url,
                candidateURLs: candidateURLs,
                resumeTime: resumeTime
            )
        }

        return true
    }

    private func stopExternalAirPlayPlayback() {
        airPlayActivationTask?.cancel()
        airPlayActivationTask = nil
        guard currentBackend == .avPlayer || externalAirPlayPlayer.currentItem != nil else { return }
        externalAirPlayItemStatusObserver?.invalidate()
        externalAirPlayItemStatusObserver = nil
        if let externalAirPlayEndObserver {
            NotificationCenter.default.removeObserver(externalAirPlayEndObserver)
            self.externalAirPlayEndObserver = nil
        }
        pendingAirPlayFallbackURLs.removeAll()
        pendingAirPlayResumeTime = nil
        externalAirPlayPlayer.pause()
        externalAirPlayPlayer.replaceCurrentItem(with: nil)
        if currentBackend == .avPlayer {
            currentBackend = .vlc
        }
    }

    private func observeExternalAirPlayItem(_ item: AVPlayerItem, candidateURL: URL, originalURL: URL) {
        externalAirPlayItemStatusObserver?.invalidate()
        if let externalAirPlayEndObserver {
            NotificationCenter.default.removeObserver(externalAirPlayEndObserver)
        }

        externalAirPlayItemStatusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.errorMsg = nil
                    self.isBuffering = false
                    debugLog("📡 [AirPlay] AVPlayer item ready: \(candidateURL.absoluteString)")
                case .failed:
                    let message = observedItem.error?.localizedDescription ?? "AirPlay playback failed"
                    self.errorMsg = message
                    self.isBuffering = false
                    debugLog("❌ [AirPlay] AVPlayer item failed: \(message)")
                    if self.isAirPlayRouteCurrentlyActive() {
                        let remainingCandidates = self.pendingAirPlayFallbackURLs
                        if !remainingCandidates.isEmpty {
                            debugLog("↪️ [AirPlay] Revalidating remaining candidates")
                            self.isBuffering = true
                            self.airPlayActivationTask?.cancel()
                            self.airPlayActivationTask = Task { [weak self] in
                                await self?.activateExternalAirPlayPlayback(
                                    originalURL: originalURL,
                                    candidateURLs: remainingCandidates,
                                    resumeTime: self?.pendingAirPlayResumeTime
                                )
                            }
                            return
                        }
                        self.playURL(originalURL)
                    }
                case .unknown:
                    debugLog("📡 [AirPlay] AVPlayer item status unknown")
                @unknown default:
                    break
                }
            }
        }

        externalAirPlayEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.currentBackend == .avPlayer else { return }
                self.isPlaying = false
                self.isBuffering = false
            }
        }
    }

    private func storeSurfaceView(_ view: UIView, for surface: VideoSurface) {
        switch surface {
        case .main:
            mainVideoView = view
        case .preview:
            previewVideoView = view
        }
    }

    private func currentViewForActiveSurface() -> UIView? {
        switch activeVideoSurface {
        case .main:
            return mainVideoView
        case .preview:
            return previewVideoView
        }
    }

    private func attachActiveSurfaceIfPossible(forceRebind: Bool) {
        guard let view = currentViewForActiveSurface() else { return }
        mountStableDrawable(in: view)

        if vlcPlayer.drawable as? UIView !== stableDrawableView {
            vlcPlayer.drawable = stableDrawableView
            return
        }

        guard forceRebind else { return }
        vlcPlayer.drawable = nil
        vlcPlayer.drawable = stableDrawableView
    }

    private func mountStableDrawable(in container: UIView) {
        if stableDrawableView.superview !== container {
            stableDrawableView.removeFromSuperview()
            container.addSubview(stableDrawableView)
        }

        stableDrawableView.frame = container.bounds
        stableDrawableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        applyVideoGravity(to: stableDrawableView)
        applyVLCGeometryForCurrentAspect()
    }

    private func installVLCMainThreadLayerWorkaroundIfNeeded() {
        guard !Self.didInstallLayerWorkaround else { return }

        let classNames = ["VLCOpenGLES2VideoView", "MobileVLCKit.VLCOpenGLES2VideoView"]
        guard let targetClass = classNames.compactMap({ NSClassFromString($0) }).first else { return }

        let selector = #selector(UIView.action(for:forKey:))
        guard let method = class_getInstanceMethod(targetClass, selector) else { return }

        let block: @convention(block) (AnyObject, CALayer, String) -> AnyObject? = { _, _, _ in
            nil
        }
        let imp = imp_implementationWithBlock(block)
        method_setImplementation(method, imp)
        Self.didInstallLayerWorkaround = true
        debugLog("🛠️ Applied VLCOpenGLES2VideoView main-thread action workaround")
    }

    private func applyVideoGravity(to view: UIView) {
        switch preferredVideoGravity {
        case .resizeAspect:
            view.contentMode = .scaleAspectFit
        case .resizeAspectFill:
            view.contentMode = .scaleAspectFill
        case .resize:
            view.contentMode = .scaleToFill
        default:
            view.contentMode = .scaleAspectFit
        }
    }

    private func applyVLCGeometryForCurrentAspect() {
        guard currentBackend == .vlc else { return }

        let ratio = preferredOutputRatio()
        switch preferredVideoGravity {
        case .resizeAspect:
            setVLCAspectRatio(nil)
            setVLCCropGeometry(nil)
        case .resizeAspectFill:
            setVLCAspectRatio(nil)
            setVLCCropGeometry(ratio)
        case .resize:
            setVLCCropGeometry(nil)
            setVLCAspectRatio(ratio)
        default:
            setVLCAspectRatio(nil)
            setVLCCropGeometry(nil)
        }
        vlcPlayer.scaleFactor = 0
    }

    private func setVLCAspectRatio(_ ratio: String?) {
        if let vlcAspectRatioPointer {
            free(vlcAspectRatioPointer)
            self.vlcAspectRatioPointer = nil
        }

        guard let ratio, !ratio.isEmpty else {
            vlcPlayer.videoAspectRatio = nil
            return
        }

        let ptr = strdup(ratio)
        self.vlcAspectRatioPointer = ptr
        vlcPlayer.videoAspectRatio = ptr
    }

    private func setVLCCropGeometry(_ ratio: String?) {
        if let vlcCropGeometryPointer {
            free(vlcCropGeometryPointer)
            self.vlcCropGeometryPointer = nil
        }

        guard let ratio, !ratio.isEmpty else {
            vlcPlayer.videoCropGeometry = nil
            return
        }

        let ptr = strdup(ratio)
        self.vlcCropGeometryPointer = ptr
        vlcPlayer.videoCropGeometry = ptr
    }

    private func preferredOutputRatio() -> String {
        let size: CGSize = {
            if let activeView = currentViewForActiveSurface(), activeView.bounds.width > 1, activeView.bounds.height > 1 {
                return activeView.bounds.size
            }
            if stableDrawableView.bounds.width > 1, stableDrawableView.bounds.height > 1 {
                return stableDrawableView.bounds.size
            }
            return UIScreen.main.bounds.size
        }()

        let width = max(1, Int(round(size.width)))
        let height = max(1, Int(round(size.height)))
        let divisor = greatestCommonDivisor(width, height)
        return "\(width / divisor):\(height / divisor)"
    }

    private func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let temp = x % y
            x = y
            y = temp
        }
        return max(x, 1)
    }

    private func updateTrackBindings() {
        let audioNames = vlcPlayer.audioTrackNames as? [String] ?? []
        let audioIDs = (vlcPlayer.audioTrackIndexes as? [NSNumber])?.map { $0.int32Value } ?? []

        mappedAudioTrackIDs = audioIDs
        if audioNames.count == audioIDs.count {
            audioTracks = audioNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            audioTracks = audioIDs.map { "Ses \($0)" }
        }

        let subtitleNames = vlcPlayer.videoSubTitlesNames as? [String] ?? []
        let subtitleIDs = (vlcPlayer.videoSubTitlesIndexes as? [NSNumber])?.map { $0.int32Value } ?? []

        let subtitlePairs: [(id: Int32, name: String)] = subtitleIDs.enumerated().compactMap { offset, subtitleID in
            guard subtitleID >= 0 else { return nil }

            let rawName: String
            if offset < subtitleNames.count {
                rawName = subtitleNames[offset]
            } else {
                rawName = "Altyazı \(subtitleID)"
            }

            let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            return (subtitleID, trimmedName.isEmpty ? "Altyazı \(subtitleID)" : trimmedName)
        }
        mappedSubtitleTrackIDs = subtitlePairs.map(\.id)
        subtitleTracks = subtitlePairs.map(\.name)

        let currentAudioTrackID = Int32(vlcPlayer.currentAudioTrackIndex)
        currentAudioIndex = mappedAudioTrackIDs.firstIndex(of: currentAudioTrackID) ?? -1

        let currentSubtitleTrackID = Int32(vlcPlayer.currentVideoSubTitleIndex)
        currentSubtitleIndex = currentSubtitleTrackID < 0
            ? -1
            : (mappedSubtitleTrackIDs.firstIndex(of: currentSubtitleTrackID) ?? -1)
    }

    private func rendererIdentifier(for item: VLCRendererItem) -> String {
        let type = item.type.lowercased()
        let name = item.name.lowercased()
        let icon = item.iconURI.lowercased()
        return "\(type)|\(name)|\(icon)"
    }

    private func refreshCastDevices() {
        castDevices = rendererItemsByID.map { key, item in
            PlaybackCastDevice(id: key, name: item.name, type: item.type)
        }
        .sorted { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func upsertRendererItem(_ item: VLCRendererItem) {
        let id = rendererIdentifier(for: item)
        rendererItemsByID[id] = item
        refreshCastDevices()
    }

    private func removeRendererItem(_ item: VLCRendererItem) {
        let id = rendererIdentifier(for: item)
        rendererItemsByID[id] = nil

        if selectedRendererID == id {
            selectedRendererID = nil
            activeCastDeviceName = nil
            restartPlaybackForRendererChange()
        }
        refreshCastDevices()
    }

    private func applySelectedRenderer() {
        #if !os(tvOS)
        if let selectedRendererID,
           let rendererItem = rendererItemsByID[selectedRendererID] {
            let success = vlcPlayer.setRendererItem(rendererItem)
            if !success {
                errorMsg = "Cast bağlantısı kurulamadı"
                self.selectedRendererID = nil
                self.activeCastDeviceName = nil
                _ = vlcPlayer.setRendererItem(nil)
            }
        } else {
            _ = vlcPlayer.setRendererItem(nil)
        }
        #endif
    }

    private func restartPlaybackForRendererChange() {
        guard let url = lastLoadedURL else { return }

        let resumeTime = time
        let wasPlaying = isPlaying

        playURL(url)

        if currentMode != .live && resumeTime > 0 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.setTime(resumeTime)
                if !wasPlaying {
                    self?.pause()
                }
            }
        } else if !wasPlaying {
            pause()
        }
    }

    private func updateState() {
        if currentBackend == .avPlayer {
            let currentSeconds = externalAirPlayPlayer.currentTime().seconds
            if currentSeconds.isFinite, !currentSeconds.isNaN, currentSeconds >= 0 {
                time = currentSeconds
            }

            let itemDuration = externalAirPlayPlayer.currentItem?.duration.seconds ?? 0
            if itemDuration.isFinite, !itemDuration.isNaN, itemDuration >= 0 {
                duration = itemDuration
            } else {
                duration = 0
            }

            if let presentationSize = externalAirPlayPlayer.currentItem?.presentationSize,
               presentationSize.width > 0,
               presentationSize.height > 0 {
                videoResolution = "\(Int(presentationSize.width))x\(Int(presentationSize.height))"
            } else {
                videoResolution = ""
            }

            let timeControlStatus = externalAirPlayPlayer.timeControlStatus
            isPlaying = timeControlStatus == .playing || externalAirPlayPlayer.rate > 0
            isBuffering = timeControlStatus == .waitingToPlayAtSpecifiedRate
            playbackSpeed = externalAirPlayPlayer.rate > 0 ? externalAirPlayPlayer.rate : playbackSpeed
            bufferProgress = duration > 0 ? Float(max(0, min(1, time / duration))) : 0
            audioTracks = []
            subtitleTracks = []
            currentAudioIndex = -1
            currentSubtitleIndex = -1

            if let itemError = externalAirPlayPlayer.currentItem?.error {
                errorMsg = itemError.localizedDescription
            }
            return
        }

        let size = vlcPlayer.videoSize
        if size != .zero {
            videoResolution = "\(Int(size.width))x\(Int(size.height))"
        }

        let currentSeconds = Double(vlcPlayer.time.intValue) / 1000.0
        if currentSeconds.isFinite, !currentSeconds.isNaN, currentSeconds >= 0 {
            time = currentSeconds
        }

        let mediaDuration = Double(vlcPlayer.media?.length.intValue ?? 0) / 1000.0
        if mediaDuration.isFinite, !mediaDuration.isNaN, mediaDuration >= 0 {
            duration = mediaDuration
        }

        isPlaying = vlcPlayer.isPlaying
        playbackSpeed = vlcPlayer.rate

        switch vlcPlayer.state {
        case .opening, .buffering:
            isBuffering = true
        case .error:
            isBuffering = false
            errorMsg = "Oynatma hatası"
        default:
            isBuffering = false
        }

        bufferProgress = duration > 0 ? Float(max(0, min(1, time / duration))) : 0

        monitorLiveVideoHealth(currentTime: time, videoSize: size)
        updateTrackBindings()
    }
}

extension iOSPlayerService: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        _ = aNotification
        Task { @MainActor in
            iOSPlayerService.shared.updateState()
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        _ = aNotification
        Task { @MainActor in
            iOSPlayerService.shared.updateState()
        }
    }
}

extension iOSPlayerService: VLCRendererDiscovererDelegate {
    nonisolated func rendererDiscovererItemAdded(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        _ = rendererDiscoverer
        Task { @MainActor in
            iOSPlayerService.shared.upsertRendererItem(item)
        }
    }

    nonisolated func rendererDiscovererItemDeleted(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        _ = rendererDiscoverer
        Task { @MainActor in
            iOSPlayerService.shared.removeRendererItem(item)
        }
    }
}
