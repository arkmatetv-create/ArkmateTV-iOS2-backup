// MARK: - iOSVideoView.swift
// Antigravity Edition - Premium Netflix-style Player
// Full controls, EPG panel, Audio/Subtitle selection, Vertical Volume, Channel List Drawer

import SwiftUI
import AVKit
import UIKit

// MARK: - Video View Dependencies
private final class ExternalAVPlayerLayerContainerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        guard let layer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer.")
        }
        return layer
    }

    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }
}

private struct ExternalAirPlayVideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let gravity: AVLayerVideoGravity

    func makeUIView(context: Context) -> ExternalAVPlayerLayerContainerView {
        let view = ExternalAVPlayerLayerContainerView()
        view.player = player
        view.playerLayer.videoGravity = gravity
        return view
    }

    func updateUIView(_ uiView: ExternalAVPlayerLayerContainerView, context: Context) {
        if uiView.player !== player {
            uiView.player = player
        }
        uiView.playerLayer.videoGravity = gravity
        uiView.playerLayer.frame = uiView.bounds
    }

    static func dismantleUIView(_ uiView: ExternalAVPlayerLayerContainerView, coordinator: ()) {
        uiView.player = nil
    }
}

struct iOSVideoView: View {
    private static let aspectModeDefaultsKey = "playerAspectMode"

    // Initial Params
    let initialUrl: URL
    let initialTitle: String
    let onDismiss: () -> Void
    
    // Internal State
    @State private var currentUrl: URL
    @State private var currentTitle: String
    @State private var streamId: Int?
    @State private var credentials: XtreamCredentials?
    @State private var playlist: [XtreamStream]
    @State private var displayedCategoryStreams: [XtreamStream]
    
    enum StreamType { case live, movie, series }
    @State private var streamType: StreamType
    @State private var plot: String?
    
    @State private var categories: [XtreamCategory]
    @State private var allStreams: [XtreamStream]
    
    // View State
    @StateObject private var viewModel = iOSPlayerViewModel()
    @ObservedObject private var playerService = iOSPlayerService.shared
    @State private var showControls = true
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var showAudioSubtitlePanel = false
    @State private var showEPGPanel = false
    @State private var showCastPanel = false
    @State private var showChannelList = false
    @State private var isLocked = false // New Lock State
    @State private var currentStreamIndex: Int = 0
    @State private var selectedCategoryId: String? = nil
    @State private var isChannelListUserScrolling = false
    @State private var channelListScrollResetWorkItem: DispatchWorkItem?
    @State private var playbackSpeed: Float = 1.0
    @State private var aspectMode: AspectMode
    @State private var didStartInitialPlayback = false
    @ObservedObject private var loc = LocalizationManager.shared
    @Environment(\.scenePhase) private var scenePhase
    
    // Favorites
    @ObservedObject private var favorites = FavoritesManager.shared
    @ObservedObject private var epgCache = EPGCacheManager.shared
    private let logoBlue = Color(red: 0.20, green: 0.50, blue: 1.00)
    private let panelBlue = Color(red: 0.02, green: 0.07, blue: 0.26)
    
    // Progress Timer
    @State private var progressTimer: Timer?
    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

    enum AspectMode: String, CaseIterable {
        case fit
        case fill
        case stretch

        var gravity: AVLayerVideoGravity {
            switch self {
            case .fit:
                return .resizeAspect
            case .fill:
                return .resizeAspectFill
            case .stretch:
                return .resize
            }
        }

        func label(loc: LocalizationManager) -> String {
            switch self {
            case .fit:
                return loc.t("aspect_fit")
            case .fill:
                return loc.t("aspect_fill")
            case .stretch:
                return loc.t("aspect_stretch")
            }
        }
    }
    
    // Init
    init(url: URL, title: String, onDismiss: @escaping () -> Void, streamId: Int? = nil, credentials: XtreamCredentials? = nil, playlist: [XtreamStream] = [], streamType: StreamType = .live, plot: String? = nil, categories: [XtreamCategory] = [], allStreams: [XtreamStream] = []) {
        self.initialUrl = url
        self.initialTitle = title
        self.onDismiss = onDismiss
        
        _currentUrl = State(initialValue: url)
        _currentTitle = State(initialValue: title)
        _streamId = State(initialValue: streamId)
        _credentials = State(initialValue: credentials)
        _playlist = State(initialValue: playlist)
        _displayedCategoryStreams = State(initialValue: playlist)
        _streamType = State(initialValue: streamType)
        _plot = State(initialValue: plot)
        _categories = State(initialValue: categories)
        _allStreams = State(initialValue: allStreams)
        _showChannelList = State(initialValue: streamType == .live)
        _showControls = State(initialValue: streamType != .live)
        let savedAspectMode = UserDefaults.standard.string(forKey: Self.aspectModeDefaultsKey)
        _aspectMode = State(initialValue: AspectMode(rawValue: savedAspectMode ?? "") ?? .fit)
    }
    
    // Correct logic: Only live if type is exactly live
    var isLive: Bool { streamType == .live }

    private var displayedPlaylist: [XtreamStream] {
        displayedCategoryStreams
    }

    private var favoriteContentType: FavoriteContentType {
        switch streamType {
        case .live:
            return .live
        case .movie:
            return .movie
        case .series:
            return .series
        }
    }

    private var historyIDsForCurrentType: Set<Int> {
        switch streamType {
        case .live:
            return Set(HistoryManager.shared.getLiveHistory())
        case .movie:
            return Set(HistoryManager.shared.getMovieHistory())
        case .series:
            return Set(HistoryManager.shared.getSeriesHistory())
        }
    }

    private func streamIdentifierForCurrentType(_ stream: XtreamStream) -> Int? {
        switch streamType {
        case .live, .movie:
            return stream.streamId
        case .series:
            return stream.seriesId ?? stream.streamId
        }
    }

    private func streamsForCategory(_ categoryId: String?) -> [XtreamStream] {
        guard let categoryId else { return playlist }

        switch categoryId {
        case "__favorites__":
            return allStreams.filter { stream in
                guard let sid = streamIdentifierForCurrentType(stream) else { return false }
                return favorites.isFavorite(String(sid), type: favoriteContentType)
            }
        case "__history__":
            return allStreams.filter { stream in
                guard let sid = streamIdentifierForCurrentType(stream) else { return false }
                return historyIDsForCurrentType.contains(sid)
            }
        case "__all__", "0":
            return allStreams
        default:
            let normalized = normalizeCategoryId(categoryId)
            return allStreams.filter { stream in
                guard let streamCategory = stream.categoryId else { return false }
                return normalizedCategoryIDs(from: streamCategory).contains(normalized)
            }
        }
    }

    private func resolvedCategoryId(for stream: XtreamStream) -> String? {
        guard let rawCategoryId = stream.categoryId else { return nil }
        let streamCategoryIDs = normalizedCategoryIDs(from: rawCategoryId)
        if let matchedCategory = categories.first(where: { streamCategoryIDs.contains($0.id) }) {
            return matchedCategory.id
        }
        return streamCategoryIDs.first
    }

    private var effectiveCategoryId: String? {
        if let selectedCategoryId {
            return selectedCategoryId
        }
        if let currentStreamId = streamId,
           let currentStream = allStreams.first(where: { streamIdentifierForCurrentType($0) == currentStreamId }) {
            return resolvedCategoryId(for: currentStream)
        }
        if let firstPlaylistStream = playlist.first {
            return resolvedCategoryId(for: firstPlaylistStream)
        }
        return nil
    }

    private func syncDisplayedPlaylist(for categoryId: String?, autoplayIfNeeded: Bool) {
        let nextPlaylist = streamsForCategory(categoryId)
        guard !nextPlaylist.isEmpty else { return }

        displayedCategoryStreams = nextPlaylist

        if let currentStreamId = streamId,
           let matchingIndex = nextPlaylist.firstIndex(where: { streamIdentifierForCurrentType($0) == currentStreamId }) {
            currentStreamIndex = matchingIndex
            return
        }

        currentStreamIndex = 0

        guard autoplayIfNeeded else { return }
        playStream(nextPlaylist[0], at: 0, showList: true)
    }

    private func channelRowAnchor(for stream: XtreamStream, index: Int) -> String {
        if let streamIdentifier = streamIdentifierForCurrentType(stream) {
            return "channel-\(streamIdentifier)"
        }
        return "channel-fallback-\(index)"
    }

    private func scrollToCurrentChannel(using proxy: ScrollViewProxy, anchor: UnitPoint) {
        guard let currentStreamId = streamId,
              let currentIndex = displayedPlaylist.firstIndex(where: { streamIdentifierForCurrentType($0) == currentStreamId }) else {
            return
        }

        proxy.scrollTo(channelRowAnchor(for: displayedPlaylist[currentIndex], index: currentIndex), anchor: anchor)
    }

    private func markChannelListUserScrolling() {
        isChannelListUserScrolling = true
        channelListScrollResetWorkItem?.cancel()

        let workItem = DispatchWorkItem {
            isChannelListUserScrolling = false
        }
        channelListScrollResetWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    private func normalizeCategoryId(_ id: String) -> String {
        id.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedCategoryIDs(from rawValue: String) -> [String] {
        rawValue
            .split(separator: ",")
            .map { normalizeCategoryId(String($0)) }
            .filter { !$0.isEmpty }
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // 1. Video Layer (always mounted to avoid renderer detach issues)
                videoLayer
                
                // 2. Touch/Gesture Layer (Youtube Style)
                HStack(spacing: 0) {
                    // LEFT: Double Tap Rewind
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if !isLive { 
                                viewModel.seekBackward(seconds: 10)
                                showSeekAnim("backward")
                            }
                        }
                        .onTapGesture(count: 1) { handleTap() }
                    
                    // CENTER: Just Toggle
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture { handleTap() }
                    
                    // RIGHT: Double Tap Forward
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if !isLive { 
                                viewModel.seekForward(seconds: 10)
                                showSeekAnim("forward")
                            }
                        }
                        .onTapGesture(count: 1) { handleTap() }
                }
                .ignoresSafeArea()
                
                // Double Tap Animation Overlay
                if let direction = showSeekOverlay {
                    seekAnimationView(direction: direction)
                }
                
                // 3. Controls
                if showControls {
                    // Use new Overlay
                    VideoPlayerOverlayView(
                        isPlaying: $viewModel.isPlaying,
                        isLocked: $isLocked,
                        showControls: $showControls,
                        volume: playerVolumeBinding,
                        brightness: $screenBrightness, // CGFloat
                        currentTime: $viewModel.currentTime, // Double
                        duration: $viewModel.duration, // Double
                        playbackSpeed: $playbackSpeed,
                        isMuted: $viewModel.isMuted,
                        title: currentTitle,
                        subtitle: currentProgramTitle,
                        isLive: isLive,
                        nextProgram: nextProgramTitle,
                        aspectRatioLabel: aspectMode.label(loc: loc),
                        channelIcon: currentStreamIcon,
                        onPlayPause: { viewModel.togglePlayPause() },
                        onSeekForward: { viewModel.seekForward(seconds: 10) },
                        onSeekBackward: { viewModel.seekBackward(seconds: 10) },
                        onNextChannel: { playNextChannel() },
                        onPrevChannel: { playPreviousChannel() },
                        onToggleLock: { isLocked.toggle() },
                        onDismiss: { handleBackFromFullscreen() },
                        onShowChannelList: { openChannelListMiniMode() },
                        onShowCastDevices: { openCastPanel() },
                        onShowAudioSubtitles: { openAudioSubtitlePanel() },
                        onShowEPG: { withAnimation { showEPGPanel.toggle() } },
                        onShowSettings: { openAudioSubtitlePanel() },
                        onCycleAspectRatio: { cycleAspectRatio() },
                        onCyclePlaybackSpeed: { cyclePlaybackSpeed() },
                        onSeekTo: { time in viewModel.seekToTime(time) },
                        onToggleMute: { viewModel.toggleMute() }
                    )
                    .transition(.opacity)
                }
                
                // 4. Status Badge
                if !viewModel.statusMessage.isEmpty && !showAudioSubtitlePanel {
                    statusBadge
                }
                
                // 5. Audio/Subtitle Panel
                if showAudioSubtitlePanel {
                    audioSubtitlePanel.transition(.scale.combined(with: .opacity)).zIndex(100)
                }
                
                // 6. Cast Panel
                if showCastPanel {
                    castPanel.transition(.scale.combined(with: .opacity)).zIndex(95)
                }

                // 7. EPG Panel
                if showEPGPanel {
                    epgPanel.transition(.move(edge: .trailing)).zIndex(90)
                }
                
                // 8. Channel List
                if showChannelList {
                    channelListDrawer(geometry: geometry).transition(.move(edge: .leading)).zIndex(110)
                }
            }
            .background(Color.black)
            .ignoresSafeArea()
            .onAppear {
                screenBrightness = UIScreen.main.brightness
                playerVolume = viewModel.volume

                if isLive {
                    showControls = false
                } else {
                    showControls = true
                }
                
                iOSPlayerService.shared.configureBackend(isLive: isLive)
                // Start on main surface for decoder stability, then optionally switch to preview.
                iOSPlayerService.shared.setActiveVideoSurface(.main)
                if !didStartInitialPlayback {
                    didStartInitialPlayback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        viewModel.play(url: currentUrl, title: currentTitle, streamId: streamId.map { String($0) }, isLiveStream: isLive)
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        iOSPlayerService.shared.recoverPlaybackAfterSurfaceSwitch()
                    }
                }
                if isLive && showChannelList {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        iOSPlayerService.shared.setActiveVideoSurface(.preview)
                        iOSPlayerService.shared.refreshVideoOutputAfterSurfaceSwitch()
                    }
                }
                iOSPlayerService.shared.setPlaybackSpeed(playbackSpeed)
                iOSPlayerService.shared.setVideoGravity(aspectMode.gravity)
                if let id = streamId {
                    switch streamType {
                    case .live: HistoryManager.shared.addLive(id)
                    case .movie: HistoryManager.shared.addMovie(id)
                    case .series: HistoryManager.shared.addSeries(id)
                    }
                    
                    // RESUME LOGIC (VOD Only)
                    if !isLive, let resumeTime = WatchProgressManager.shared.getResumeTime(streamId: String(id)) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            // Directly seek using exposed method
                            viewModel.seekToTime(resumeTime)
                            showTempStatus(loc.t("resume_from_last_position"))
                        }
                    }
                }
                
                if let id = streamId, let creds = credentials {
                    viewModel.loadEPG(streamId: id, credentials: creds)
                }
                
                if let idx = playlist.firstIndex(where: { $0.streamId == streamId }) {
                    currentStreamIndex = idx
                } else if !playlist.isEmpty {
                    if let idx = playlist.firstIndex(where: { $0.name == currentTitle }) {
                        currentStreamIndex = idx
                    }
                }
                if isLive {
                    syncDisplayedPlaylist(for: effectiveCategoryId, autoplayIfNeeded: false)
                }
                scheduleHideControls()
                
                // START WATCH PROGRESS TIMER
                progressTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak viewModel] _ in
                    guard let viewModel = viewModel else { return }
                    Task { @MainActor in
                        if !isLive, let id = streamId, viewModel.currentTime > 5, viewModel.duration > 0 {
                            WatchProgressManager.shared.saveProgress(
                                streamId: String(id),
                                time: viewModel.currentTime,
                                duration: viewModel.duration
                            )
                        }
                    }
                }
            }
            .onDisappear {
                viewModel.stopCastDiscovery()
                iOSPlayerService.shared.stopAndReleaseVideoOutput()
                progressTimer?.invalidate()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    viewModel.pause()
                } else if phase == .active {
                    screenBrightness = UIScreen.main.brightness
                }
            }
            .onChange(of: screenBrightness) { _, newValue in
                UIScreen.main.brightness = max(0, min(1, newValue))
            }
            .onChange(of: viewModel.volume) { _, newValue in
                if abs(playerVolume - newValue) > 0.01 {
                    playerVolume = newValue
                }
            }
            .onChange(of: selectedCategoryId) { _, newValue in
                guard isLive else { return }
                // Category changes should only refresh the visible list.
                // Keep the currently playing channel active until the user explicitly selects another one.
                syncDisplayedPlaylist(for: newValue, autoplayIfNeeded: false)
            }
        }
    }
    
    private func handleTap() {
        if viewModel.activeSeekPreview != nil {
            viewModel.finalizeSeek()
            return
        }
        
        if showChannelList {
            closeChannelListToFullscreen()
        } else if showEPGPanel {
            withAnimation { showEPGPanel = false }
        } else if showCastPanel {
            closeCastPanel()
        } else if showAudioSubtitlePanel {
            withAnimation { showAudioSubtitlePanel = false }
        } else {
            toggleControls()
        }
    }
    
    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.25)) { showControls.toggle() }
        if showControls { scheduleHideControls() }
    }

    private func openAudioSubtitlePanel() {
        viewModel.refreshTracks()
        withAnimation { showAudioSubtitlePanel = true }
    }

    private func openCastPanel() {
        viewModel.startCastDiscovery()
        withAnimation { showCastPanel = true }
    }

    private func closeCastPanel() {
        withAnimation { showCastPanel = false }
    }
    
    @ViewBuilder
    private var videoLayer: some View {
        if playerService.currentBackend == .avPlayer, let avPlayer = playerService.avPlayer {
            ExternalAirPlayVideoSurface(
                player: avPlayer,
                gravity: aspectMode.gravity
            )
            .id("main-avplayer-airplay")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .disabled(true)
        } else {
            VLCVideoContainer(
                mediaPlayer: iOSPlayerService.shared.mediaPlayerInstance,
                shouldAttach: true,
                surface: .main
            )
                .id("main-vlc-stable")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .disabled(true)
        }
    }
    
    // MARK: - Seek Animation
    @State private var showSeekOverlay: String?
    private func showSeekAnim(_ direction: String) {
        withAnimation { showSeekOverlay = direction }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            withAnimation { showSeekOverlay = nil }
        }
    }
    
    private func seekAnimationView(direction: String) -> some View {
        HStack {
            if direction == "backward" { 
                VStack { Image(systemName: "gobackward.10").font(.system(size: 40)); Text("10s").font(.headline) }
                .foregroundColor(.white).padding(30).background(Color.black.opacity(0.6)).clipShape(Circle()).transition(.opacity); Spacer() 
            }
            if direction == "forward" { 
                Spacer(); VStack { Image(systemName: "goforward.10").font(.system(size: 40)); Text("10s").font(.headline) }
                .foregroundColor(.white).padding(30).background(Color.black.opacity(0.6)).clipShape(Circle()).transition(.opacity) 
            }
        }.allowsHitTesting(false)
    }
    
    private func showTempStatus(_ msg: String) {
        viewModel.statusMessage = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if viewModel.statusMessage == msg { viewModel.statusMessage = "" }
        }
    }

    private func cycleAspectRatio() {
        let allModes = AspectMode.allCases
        guard let currentIndex = allModes.firstIndex(of: aspectMode) else { return }
        let nextIndex = (currentIndex + 1) % allModes.count
        aspectMode = allModes[nextIndex]
        UserDefaults.standard.set(aspectMode.rawValue, forKey: Self.aspectModeDefaultsKey)
        iOSPlayerService.shared.setVideoGravity(aspectMode.gravity)
        showTempStatus("\(loc.t("aspect_ratio")): \(aspectMode.label(loc: loc))")
    }

    private func cyclePlaybackSpeed() {
        guard let currentIndex = speedOptions.firstIndex(of: playbackSpeed) else {
            playbackSpeed = 1.0
            iOSPlayerService.shared.setPlaybackSpeed(playbackSpeed)
            viewModel.setSpeed(playbackSpeed)
            return
        }

        let nextIndex = (currentIndex + 1) % speedOptions.count
        playbackSpeed = speedOptions[nextIndex]
        iOSPlayerService.shared.setPlaybackSpeed(playbackSpeed)
        viewModel.setSpeed(playbackSpeed)
        showTempStatus("\(loc.t("speed")): \(String(format: "%.2gx", playbackSpeed))")
    }
    
    // MARK: - EPG Helpers
    private var currentProgramTitle: String? {
        viewModel.currentProgram?.title
    }
    
    private var nextProgramTitle: String? {
        guard let current = viewModel.currentProgram, 
              let idx = viewModel.dailyEPG.firstIndex(where: { $0.start == current.start }) else { return nil }
        if idx + 1 < viewModel.dailyEPG.count {
            return viewModel.dailyEPG[idx + 1].title
        }
        return nil
    }

    private var currentStreamIcon: URL? {
        if displayedPlaylist.indices.contains(currentStreamIndex) {
            let stream = displayedPlaylist[currentStreamIndex]
            if let icon = stream.streamIcon, let url = URL(string: icon) {
                return url
            }
        }
        return nil
    }

    // Legacy controlsOverlay function removed as we use VideoPlayerOverlayView now.
    // Keeping empty or removing blocks to save space.

    
    // RENAMED from brightness to screenBrightness to avoid conflict
    @State private var screenBrightness: CGFloat = UIScreen.main.brightness
    @State private var playerVolume: Float = 100

    private var playerVolumeBinding: Binding<Float> {
        Binding(
            get: { playerVolume },
            set: { newValue in
                let clampedVolume = max(0, min(100, newValue))
                if abs(playerVolume - clampedVolume) > 0.01 {
                    playerVolume = clampedVolume
                }
                if abs(viewModel.volume - clampedVolume) > 0.01 || viewModel.isMuted != (clampedVolume == 0) {
                    viewModel.setVolume(clampedVolume)
                }
            }
        )
    }
    
    // Removed legacy sub-components (verticalBrightnessSlider, topBar, centerControls, bottomBar, verticalVolumeSlider)

    
    private var audioSubtitlePanel: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { withAnimation { showAudioSubtitlePanel = false } }
            VStack(spacing: 20) {
                Text(loc.t("audio_subtitle")).font(.headline).foregroundColor(.white)
                HStack(alignment: .top, spacing: 30) {
                    // Audio Section
                    VStack(alignment: .leading, spacing: 10) {
                        Label(loc.t("audio"), systemImage: "speaker.wave.2")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(viewModel.audioTracks) { track in
                                    trackItem(
                                        name: track.name.isEmpty ? "\(loc.t("track")) \(track.id)" : track.name,
                                        selected: viewModel.currentAudioTrackId == track.id
                                    ) {
                                        viewModel.selectAudioTrack(track.id)
                                        showTempStatus("\(loc.t("audio")): \(track.name.isEmpty ? "\(loc.t("track")) \(track.id)" : track.name)")
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                    }.frame(width: 220)
                    
                    Divider().background(Color.white.opacity(0.2))
                    
                    // Subtitle Section
                    VStack(alignment: .leading, spacing: 10) {
                        Label(loc.t("subtitles"), systemImage: "captions.bubble")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                trackItem(name: loc.t("off"), selected: viewModel.currentSubtitleTrackId == -1) {
                                    viewModel.selectSubtitleTrack(-1)
                                    showTempStatus("\(loc.t("subtitles")): \(loc.t("off"))")
                                }
                                ForEach(viewModel.subtitleTracks) { track in
                                    trackItem(
                                        name: track.name.isEmpty ? "\(loc.t("track")) \(track.id)" : track.name,
                                        selected: viewModel.currentSubtitleTrackId == track.id
                                    ) {
                                        viewModel.selectSubtitleTrack(track.id)
                                        showTempStatus("\(loc.t("subtitles")): \(track.name.isEmpty ? "\(loc.t("track")) \(track.id)" : track.name)")
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                    }.frame(width: 220)
                }
                
                Button(loc.t("close")) { withAnimation { showAudioSubtitlePanel = false } }
                    .font(.body.weight(.medium))
                    .foregroundColor(.white)
                    .padding(.top, 5)
            }
            .padding(24)
            .background(Color(red: 0.15, green: 0.15, blue: 0.18).opacity(0.95))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 10)
        }
    }
    
    private func trackItem(name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack { Text(name).foregroundColor(selected ? .white : .gray).lineLimit(1); Spacer(); if selected { Image(systemName: "checkmark").foregroundColor(logoBlue) } }.padding(8).background(selected ? Color.white.opacity(0.1) : Color.clear).cornerRadius(6) }
    }

    private var castPanel: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { closeCastPanel() }

            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    Image(systemName: "tv.badge.wifi")
                        .foregroundColor(logoBlue)
                    Text("WiFi Cast / DLNA")
                        .font(.headline)
                        .foregroundColor(.white)
                }

                if let activeName = viewModel.activeCastDeviceName, !activeName.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("\(loc.t("connected_device")): \(activeName)")
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Spacer()
                        Button(action: {
                            viewModel.disconnectCastDevice()
                            showTempStatus(loc.t("cast_disconnected"))
                        }) {
                            Text(loc.t("disconnect"))
                                .font(.caption.bold())
                                .foregroundColor(.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.15))
                                .cornerRadius(8)
                        }
                    }
                    .padding()
                    .background(Color.green.opacity(0.08))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.green.opacity(0.3), lineWidth: 1)
                    )
                }

                if viewModel.castDevices.isEmpty {
                    VStack(spacing: 12) {
                        if viewModel.isSearchingCastDevices {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.2)
                            Text(loc.t("searching_devices"))
                                .foregroundColor(.gray)
                        } else {
                            Image(systemName: "wifi.slash")
                                .font(.system(size: 32))
                                .foregroundColor(.gray.opacity(0.6))
                            Text(loc.t("no_cast_devices"))
                                .foregroundColor(.gray)
                        }
                    }
                    .frame(height: 120)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(viewModel.castDevices, id: \.id) { device in
                                Button(action: {
                                    viewModel.connectCastDevice(id: device.id)
                                    showTempStatus("\(loc.t("cast_connected")): \(device.name)")
                                    closeCastPanel()
                                }) {
                                    HStack {
                                        Image(systemName: castIcon(for: device.type))
                                            .foregroundColor(logoBlue)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(device.name)
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Text(device.type.uppercased())
                                                .font(.caption2)
                                                .foregroundColor(.gray)
                                        }
                                        Spacer()
                                        if viewModel.activeCastDeviceName == device.name {
                                            Image(systemName: "checkmark")
                                                .foregroundColor(.green)
                                        }
                                    }
                                    .padding()
                                    .background(Color.white.opacity(0.1))
                                    .cornerRadius(10)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 250)
                }

                Button(action: {
                    viewModel.startCastDiscovery()
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text(loc.t("search"))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(logoBlue)
                }

                Button(loc.t("close")) {
                    closeCastPanel()
                }
                .font(.body.weight(.medium))
                .foregroundColor(.white)
                .padding(.top, 5)
            }
            .padding(24)
            .frame(width: 340)
            .background(Color(red: 0.15, green: 0.15, blue: 0.18).opacity(0.95))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 10)
        }
    }

    private func castIcon(for type: String) -> String {
        let lowered = type.lowercased()
        if lowered.contains("cast") {
            return "tv.and.hifispeaker.fill"
        }
        if lowered.contains("upnp") || lowered.contains("dlna") {
            return "tv.badge.wifi"
        }
        return "display"
    }
    
    // ... [Rest of file identical]
    
    private var epgPanel: some View {
        HStack(spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(isLive ? loc.t("epg_schedule") : loc.t("movie_info"))
                        .font(.headline)
                    Spacer()
                    if isLive {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Date(), style: .time)
                                .font(.caption.bold())
                            Text(Date(), style: .date)
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.1))

                if isLive {
                    if viewModel.dailyEPG.isEmpty {
                        VStack {
                            Text(loc.t("no_program_info"))
                                .foregroundColor(.gray)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(viewModel.dailyEPG) { program in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(program.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(isCurrentProgram(program) ? logoBlue : .white)
                                        Text(formatEPGTime(program.start, program.end))
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                    .padding()
                                    .background(isCurrentProgram(program) ? logoBlue.opacity(0.12) : Color.clear)
                                    .overlay(
                                        Rectangle()
                                            .frame(height: 1)
                                            .foregroundColor(Color.white.opacity(0.1)),
                                        alignment: .bottom
                                    )
                                }
                            }
                        }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(currentTitle)
                                .font(.title2.bold())
                                .foregroundColor(.white)
                            
                            if let description = plot, !description.isEmpty {
                                Text(description)
                                    .font(.body)
                                    .foregroundColor(.white.opacity(0.75))
                                    .lineSpacing(6)
                                    .multilineTextAlignment(.leading)
                            } else {
                                Text(loc.t("no_description_available"))
                                    .font(.body)
                                    .foregroundColor(.gray)
                            }
                            
                            Spacer()
                        }
                        .padding(24)
                    }
                }
            }
            .frame(width: 400)
            .background(Color.black.opacity(0.95))
        }
    }
    
    private func channelListDrawer(geometry: GeometryProxy) -> some View {
        HStack(spacing: 0) {
            channelListLeftPanel(geometry: geometry)
            Divider().background(Color.white.opacity(0.15))
            channelListRightPanel(geometry: geometry)
        }
        .background(Color.black.opacity(0.14))
    }

    private func channelListLeftPanel(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: { onDismiss() }) {
                    Image(systemName: "chevron.left")
                        .font(.title3)
                        .foregroundColor(.white)
                }
                
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 38, height: 38)
                
                Text("Arkmate TV")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.92))
            
            HStack {
                Button(action: { shiftCategory(by: -1) }) {
                    Image(systemName: "chevron.left")
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                
                Spacer()
                Text(activeCategoryName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                
                Button(action: { shiftCategory(by: 1) }) {
                    Image(systemName: "chevron.right")
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.05))
            
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(displayedPlaylist.enumerated()), id: \.offset) { index, item in
                            channelRow(index: index, item: item)
                                .id(channelRowAnchor(for: item, index: index))
                            
                            Divider()
                                .background(Color.white.opacity(0.08))
                        }
                    }
                    .id(effectiveCategoryId ?? "default-category")
                }
                .onAppear {
                    scrollToCurrentChannel(using: proxy, anchor: .center)
                }
                .onChange(of: selectedCategoryId) { _, _ in
                    if let currentStreamId = streamId,
                       let currentIdx = displayedPlaylist.firstIndex(where: { streamIdentifierForCurrentType($0) == currentStreamId }) {
                        proxy.scrollTo(channelRowAnchor(for: displayedPlaylist[currentIdx], index: currentIdx), anchor: .center)
                    } else if !displayedPlaylist.isEmpty {
                        proxy.scrollTo(channelRowAnchor(for: displayedPlaylist[0], index: 0), anchor: .top)
                    }
                }
                .onChange(of: streamId) { _, newValue in
                    guard !isChannelListUserScrolling,
                          let newValue,
                          let currentIdx = displayedPlaylist.firstIndex(where: { streamIdentifierForCurrentType($0) == newValue }) else { return }
                    proxy.scrollTo(channelRowAnchor(for: displayedPlaylist[currentIdx], index: currentIdx), anchor: .center)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { _ in markChannelListUserScrolling() }
                        .onEnded { _ in markChannelListUserScrolling() }
                )
            }
            
            Text("v1.2")
                .font(.caption)
                .foregroundColor(.gray.opacity(0.7))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: min(geometry.size.width * 0.38, 600))
        .background(Color.black.opacity(0.9))
    }

    private func channelListRightPanel(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                
                Text(Date(), style: .time)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                
                Text(Date(), style: .date)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.leading, 20)
                
                Spacer()
                
                Button(action: {}) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(panelBlue.opacity(0.55))
            
            HStack(spacing: 14) {
                channelPreviewTile
                
                VStack(alignment: .leading, spacing: 10) {
                    Text(loc.t("live_badge"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(logoBlue.opacity(0.9))
                        .cornerRadius(2)
                    
                    Text(currentTitle)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                    
                    if let current = viewModel.currentProgram {
                        Text(current.title)
                            .font(.system(size: 15))
                            .foregroundColor(logoBlue.opacity(0.9))
                            .lineLimit(2)
                        
                        Text(formatEPGTime(current.start, current.end))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                    } else {
                        Text(loc.t("no_program_info"))
                            .font(.system(size: 16))
                            .foregroundColor(.gray)
                    }
                }
                .frame(width: min(geometry.size.width * 0.28, 320), alignment: .topLeading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.24))
                .cornerRadius(14)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                closeChannelListToFullscreen()
            }
            .frame(height: min(geometry.size.height * 0.44, 340))
            .padding(.horizontal, 14)
            .padding(.top, 8)
            
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if viewModel.dailyEPG.isEmpty {
                        Text(loc.t("no_program_info"))
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.gray)
                            .padding(.top, 12)
                    } else {
                        ForEach(viewModel.dailyEPG) { program in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(formatEPGTime(program.start, program.end))
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(isCurrentProgram(program) ? logoBlue : .white)
                                
                                Text(program.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white)
                                
                                Text(program.description?.isEmpty == false ? (program.description ?? "") : loc.t("no_description_available"))
                                    .font(.system(size: 14))
                                    .foregroundColor(.gray)
                                    .lineLimit(2)
                            }
                            .padding(.bottom, 8)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.08, blue: 0.15),
                    Color(red: 0.02, green: 0.05, blue: 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var channelPreviewTile: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.black.opacity(0.9))

            if isLive {
                VLCVideoContainer(
                    mediaPlayer: iOSPlayerService.shared.mediaPlayerInstance,
                    shouldAttach: isLive && showChannelList,
                    surface: .preview
                )
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                if !viewModel.isPlaying {
                    Image(systemName: "tv.fill")
                        .font(.system(size: 34))
                        .foregroundColor(.gray)
                }
            } else if let iconURL = currentStreamIcon {
                AsyncImage(url: iconURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(24)
                    default:
                        Image(systemName: "tv.fill")
                            .font(.system(size: 34))
                            .foregroundColor(.gray)
                    }
                }
            } else {
                Image(systemName: "tv.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.gray)
            }
            
            Text(loc.t("now_badge"))
                .font(.caption.bold())
                .foregroundColor(.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.red)
                .cornerRadius(4)
                .padding(8)
        }
        .aspectRatio(16/9, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .overlay(
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())
                .onTapGesture {
                    closeChannelListToFullscreen()
                }
        )
    }

    private func channelRow(index: Int, item: XtreamStream) -> some View {
        let isSelected = item.streamId == streamId
        
        return Button(action: { playChannel(at: index) }) {
            HStack(spacing: 12) {
                Text("\(index + 1)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 28, alignment: .trailing)
                
                StreamThumbnail(url: item.streamIcon, size: 44)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(programTitle(for: item))
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
                
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isSelected ? logoBlue.opacity(0.35) : Color.clear)
        }
        .buttonStyle(.plain)
    }

    private var activeCategoryName: String {
        if let effectiveCategoryId,
           let selected = categories.first(where: { $0.id == effectiveCategoryId }) {
            return selected.name
        }
        return loc.t("all")
    }

    private func shiftCategory(by offset: Int) {
        guard !categories.isEmpty else { return }
        
        let allCategoryIds = categories.map { $0.id }
        let currentId = effectiveCategoryId ?? allCategoryIds.first
        let currentIndex = allCategoryIds.firstIndex(of: currentId ?? "") ?? 0

        // Skip empty categories while cycling to avoid blank channel list.
        for step in 1...allCategoryIds.count {
            let candidateIndex = (currentIndex + (offset * step) + allCategoryIds.count * 2) % allCategoryIds.count
            let candidateId = allCategoryIds[candidateIndex]
            if !streamsForCategory(candidateId).isEmpty {
                selectedCategoryId = candidateId
                return
            }
        }

        let nextIndex = (currentIndex + offset + allCategoryIds.count) % allCategoryIds.count
        selectedCategoryId = allCategoryIds[nextIndex]
    }

    private func programTitle(for stream: XtreamStream) -> String {
        guard let id = stream.streamId else { return loc.t("not_available") }
        if let current = epgCache.getCurrentProgram(for: id) {
            return current.title
        }
        return loc.t("not_available")
    }
    
    private func categoryButton(name: String, id: String?, icon: String?, selected: Bool) -> some View {
        Button(action: { selectedCategoryId = id }) {
            HStack {
                if let icon = icon {
                    Image(systemName: icon)
                        .foregroundColor(selected ? (id == "__favorites__" ? .yellow : logoBlue) : .gray)
                        .frame(width: 24)
                }

                Text(name)
                    .font(.subheadline)
                    .foregroundColor(selected ? .white : .gray)
                    .lineLimit(1)

                Spacer()

                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption)
                        .foregroundColor(logoBlue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? Color.white.opacity(0.1) : Color.clear)
            .cornerRadius(6)
        }
        .contentShape(Rectangle())
        .buttonStyle(.plain)
    }
    
    // Removed helper functions no longer needed: progressBar
    
    private var statusBadge: some View { Text(viewModel.statusMessage).font(.headline).foregroundColor(.white).padding(.horizontal, 16).padding(.vertical, 8).background(Color.black.opacity(0.7)).cornerRadius(20).transition(.scale.combined(with: .opacity)) }
    
    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        // Don't auto-hide if Channel List is open
        if showChannelList { return }
        
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.5)) {
                        showControls = false
                    }
                }
            }
        }
    }

    private func closeChannelListToFullscreen() {
        let needsSurfaceRestore = playerService.activeVideoSurface != .main
        guard showChannelList || needsSurfaceRestore else {
            showControls = true
            scheduleHideControls()
            return
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            showChannelList = false
            showControls = true
        }
        guard needsSurfaceRestore else {
            scheduleHideControls()
            return
        }

        // Switch surface only after drawer animation settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            playerService.setActiveVideoSurface(.main)
            playerService.recoverPlaybackAfterSurfaceSwitch()
        }
        scheduleHideControls()
    }

    private func openChannelListMiniMode() {
        let needsSurfaceSwitch = playerService.activeVideoSurface != .preview
        if showChannelList && !needsSurfaceSwitch {
            showControls = false
            return
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            showChannelList = true
            showControls = false
        }
        guard needsSurfaceSwitch else { return }

        // Switch to preview surface after layout is stable.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            playerService.setActiveVideoSurface(.preview)
            playerService.refreshVideoOutputAfterSurfaceSwitch()
        }
    }
    
    private func formatEPGTime(_ start: Date?, _ end: Date?) -> String { guard let s = start, let e = end else { return "" }; let formatter = DateFormatter(); formatter.dateFormat = "HH:mm"; return "\(formatter.string(from: s)) - \(formatter.string(from: e))" }
    private func isCurrentProgram(_ program: EPGProgram) -> Bool { let now = Date(); return program.start <= now && program.end >= now }
    private func playNextChannel() { navigateChannel(offset: 1) }
    private func playPreviousChannel() { navigateChannel(offset: -1) }
    private func navigateChannel(offset: Int, showList: Bool = false) {
        let playlist = displayedPlaylist; guard !playlist.isEmpty else { return }
        var index = currentStreamIndex; if let currentId = streamId, let found = playlist.firstIndex(where: { streamIdentifierForCurrentType($0) == currentId }) { index = found }
        let nextIndex = (index + offset + playlist.count) % playlist.count
        playChannel(at: nextIndex, showList: showList)
    }
    private func playChannel(at index: Int, showList: Bool = true) {
        let playlist = displayedPlaylist; guard index >= 0 && index < playlist.count else { return }
        playStream(playlist[index], at: index, showList: showList)
    }

    private func playStream(_ stream: XtreamStream, at index: Int, showList: Bool = true) {
        currentStreamIndex = index
        streamId = stream.streamId
        currentTitle = stream.name // Update title state
        if let urlStr = NetworkManager.shared.buildStreamURL(stream: stream, credentials: credentials ?? XtreamCredentials(url: "", username: "", password: "")) {
            currentUrl = urlStr // Update url state
            iOSPlayerService.shared.configureBackend(isLive: true)
            viewModel.play(url: urlStr, title: stream.name, streamId: stream.streamId.map { String($0) }, isLiveStream: true)
            if let id = stream.streamId, let creds = credentials { viewModel.loadEPG(streamId: id, credentials: creds) }
            if let id = stream.streamId { HistoryManager.shared.addLive(id) }
            
            if showList {
                if showChannelList {
                    showControls = false
                } else {
                    // Keep guide mode with active mini playback.
                    openChannelListMiniMode()
                }
            } else {
                // Stay in fullscreen with controls briefly visible
                showControls = true
                scheduleHideControls()
            }
        }
    }

    private func dismissPlayer() {
        viewModel.stopCastDiscovery()
        iOSPlayerService.shared.stopAndReleaseVideoOutput()
        onDismiss()
    }

    private func handleBackFromFullscreen() {
        if isLive {
            openChannelListMiniMode()
            return
        }
        dismissPlayer()
    }
}
#Preview { Text("Video View") }
