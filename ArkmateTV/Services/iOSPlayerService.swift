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
    private let stableDrawableView = UIView(frame: .zero)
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
    private var vlcAspectRatioPointer: UnsafeMutablePointer<Int8>?
    private var vlcCropGeometryPointer: UnsafeMutablePointer<Int8>?

    private var stateTimer: Timer?
    private static var didInstallLayerWorkaround = false

    // MARK: - Public accessors used by current UI code
    var avPlayer: AVPlayer? {
        nil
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
        configureAudioSession()
        setupBackgroundObservers()
        startStateTimer()
        updateTrackBindings()

        print("🔧 VLC player service ready")
        print("🧩 [VLC] library options: \(VLCPlaybackOptions.globalLibraryOptions)")
    }

    deinit {
        stateTimer?.invalidate()
        vlcDiscoverers.forEach { discoverer in
            discoverer.stop()
            discoverer.delegate = nil
        }
        vlcDiscoverers.removeAll()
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

        guard currentBackend == .vlc, let url = lastLoadedURL else { return }

        if isAirPlayActive {
            print("📡 [AirPlay] Route active, reloading current stream")
            playURL(url)
            return
        }

        print("📱 [AirPlay] Route inactive, rebinding local video surface")
        attachActiveSurfaceIfPossible(forceRebind: true)
        if currentMode == .live && !vlcPlayer.isPlaying {
            vlcPlayer.play()
        }
    }

    // MARK: - Routing
    func configureBackend(isLive: Bool) {
        currentMode = isLive ? .live : .vod
        currentBackend = .vlc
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
            print("📺 Attaching stable drawable to VLC [\(surface)]")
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

            print("🛠️ [VLC] Surface recovery retry (needsRetry=\(needsRetry), hevc=\(isHEVCStream), highProfile=\(isHighBitrateProfile))")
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
        errorMsg = nil
        duration = 0
        time = 0
        bufferProgress = 0

        playURL(url)
    }

    func play() {
        if vlcPlayer.media == nil, let url = lastLoadedURL {
            playURL(url)
            return
        }
        vlcPlayer.play()
    }

    func pause() {
        vlcPlayer.pause()
    }

    func stopAndReleaseVideoOutput() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.stopAndReleaseVideoOutput()
            }
            return
        }

        vlcPlayer.stop()
        vlcPlayer.drawable = nil
        stableDrawableView.removeFromSuperview()
        mainVideoView = nil
        previewVideoView = nil
        isPlaying = false
        isBuffering = false
    }

    func setTime(_ seconds: Double) {
        guard currentMode != .live else { return }

        let safeSeconds = max(0, seconds)
        if duration > 0 {
            let progress = Float(min(safeSeconds / duration, 1.0))
            vlcPlayer.position = progress
        } else {
            vlcPlayer.time = VLCTime(int: Int32(safeSeconds * 1000))
        }
    }

    func setVolume(_ volume: Int) {
        let safeVolume = max(0, min(100, volume))
        vlcPlayer.audio?.volume = Int32(safeVolume)
        vlcPlayer.audio?.isMuted = (safeVolume == 0)
    }

    func setPlaybackSpeed(_ speed: Float) {
        let clamped = max(0.5, min(2.0, speed))
        playbackSpeed = clamped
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
            if #available(iOS 13.0, *) {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    policy: .longFormVideo,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
            } else {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
            }
            try session.setActive(true, options: [])
        } catch {
            print("⚠️ Audio session configuration failed: \(error.localizedDescription)")
        }
        #endif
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

    private func playURL(_ url: URL) {
        let runOnMain = { [weak self] in
            guard let self else { return }

            self.installVLCMainThreadLayerWorkaroundIfNeeded()

            self.vlcPlayer.stop()

            let media = VLCMedia(url: url)
            var optionStrings = VLCPlaybackOptions.safeMediaOptionStrings(networkCaching: 3000)
            let debugStreamName: String = {
                let explicitName = self.lastLoadedStreamName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !explicitName.isEmpty { return explicitName }
                return url.lastPathComponent
            }()
            let normalizedName = debugStreamName.lowercased()
            let containsHEVC = normalizedName.contains("hevc")
            let containsUHD = normalizedName.contains("uhd")
            let containsFHD = normalizedName.contains("fhd")
            let forceSoftwareDecode = containsHEVC
            if forceSoftwareDecode {
                optionStrings.append(contentsOf: VLCPlaybackOptions.softwareDecodeOptionStrings())
            }

            let hwMode = forceSoftwareDecode ? "software-forced" : "auto"
            print("🎬 [VLC] stream=\"\(debugStreamName)\" containsHEVC=\(containsHEVC) containsUHD=\(containsUHD) containsFHD=\(containsFHD) hwDecodeMode=\(hwMode)")
            print("🧩 [VLC] applying media options: \(optionStrings)")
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
        print("🛠️ Applied VLCOpenGLES2VideoView main-thread action workaround")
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

        #if DEBUG
        let crop = vlcCropGeometryPointer != nil ? ratio : "default"
        let aspect = vlcAspectRatioPointer != nil ? ratio : "default"
        print("📐 [VLC] gravity=\(preferredVideoGravity.rawValue) aspect=\(aspect) crop=\(crop)")
        #endif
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
            audioTracks = audioNames
        } else {
            audioTracks = audioIDs.map { "Ses \($0)" }
        }

        let subtitleNames = vlcPlayer.videoSubTitlesNames as? [String] ?? []
        let subtitleIDs = (vlcPlayer.videoSubTitlesIndexes as? [NSNumber])?.map { $0.int32Value } ?? []

        mappedSubtitleTrackIDs = subtitleIDs
        if subtitleNames.count == subtitleIDs.count {
            subtitleTracks = subtitleNames
        } else {
            subtitleTracks = subtitleIDs.map { "Altyazı \($0)" }
        }

        let currentAudioTrackID = Int32(vlcPlayer.currentAudioTrackIndex)
        currentAudioIndex = mappedAudioTrackIDs.firstIndex(of: currentAudioTrackID) ?? -1

        let currentSubtitleTrackID = Int32(vlcPlayer.currentVideoSubTitleIndex)
        currentSubtitleIndex = mappedSubtitleTrackIDs.firstIndex(of: currentSubtitleTrackID) ?? -1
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
