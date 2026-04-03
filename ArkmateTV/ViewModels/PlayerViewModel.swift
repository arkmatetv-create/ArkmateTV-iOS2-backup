import SwiftUI
import AVFoundation
import Combine

#if !targetEnvironment(simulator)
import MobileVLCKit
#endif

// MARK: - Unified Player ViewModel
class UnifiedPlayerViewModel: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var progress: Float = 0
    @Published var errorMessage: String?
    @Published var showControls: Bool = true
    
    private var engine: VideoPlayerEngine
    private var updateTimer: Timer?
    private var hideControlsTask: Task<Void, Never>?
    
    #if targetEnvironment(simulator)
    let avWrapper = AVPlayerWrapper()
    var player: AVPlayer? { avWrapper.getPlayer() }
    #else
    let vlcWrapper = VLCPlayerWrapper()
    var mediaPlayer: VLCMediaPlayer { vlcWrapper.mediaPlayer }
    #endif
    
    init() {
        #if targetEnvironment(simulator)
        debugLog("🔧 Simulator Mode - AVPlayer (M2/M3 Mac Safe)")
        engine = avWrapper
        #else
        debugLog("📱 Real Device - VLCKit (HW Acceleration ON)")
        engine = vlcWrapper
        #endif
        setupCallbacks()
    }
    
    private func setupCallbacks() {
        engine.onStateChange = { [weak self] state in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch state {
                case .idle: self.isLoading = false; self.isPlaying = false
                case .loading: self.isLoading = true; self.errorMessage = nil
                case .playing: self.isLoading = false; self.isPlaying = true
                case .paused: self.isPlaying = false
                case .error(let msg): self.isLoading = false; self.errorMessage = msg
                case .ended: self.isPlaying = false
                }
            }
        }
        
        updateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.currentTime = self.engine.currentTime
                self.duration = self.engine.duration
                self.progress = self.engine.progress
                self.isPlaying = self.engine.isPlaying
            }
        }
    }
    
    func play(url: URL) { 
        debugLog("🎬 ViewModel: Playing URL")
        engine.play(url: url) 
    }
    
    func play(stream: XtreamStream, credentials: XtreamCredentials) {
        guard let url = NetworkManager.shared.buildStreamURL(stream: stream, credentials: credentials) else {
            errorMessage = "URL oluşturulamadı"
            return
        }
        play(url: url)
    }
    
    func togglePlayPause() { 
        if engine.isPlaying { 
            engine.pause() 
        } else { 
            engine.resume() 
        } 
    }
    
    func seek(to progress: Float) { engine.seek(to: progress) }
    func skipForward() { engine.skipForward(10) }
    func skipBackward() { engine.skipBackward(10) }
    
    func stop() {
        updateTimer?.invalidate()
        hideControlsTask?.cancel()
        engine.stop()
    }
    
    func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleHideControls() }
    }
    
    func scheduleHideControls() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run { withAnimation(.easeInOut(duration: 0.3)) { self.showControls = false } }
        }
    }
    
    var currentTimeString: String { formatTime(currentTime) }
    var durationString: String { formatTime(duration) }
    
    private func formatTime(_ seconds: Double) -> String {
        guard !seconds.isNaN && seconds.isFinite && seconds >= 0 else { return "00:00" }
        let hrs = Int(seconds) / 3600
        let mins = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        return hrs > 0 ? String(format: "%d:%02d:%02d", hrs, mins, secs) : String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Playlist Profile
struct PlaylistProfile: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var playerName: String
    var url: String
    var username: String
    var password: String
    var lastUsedAt: Date = Date()
    
    enum CodingKeys: String, CodingKey {
        case id
        case playerName
        case url
        case username
        case password
        case lastUsedAt
    }
    
    init(
        id: UUID = UUID(),
        playerName: String,
        url: String,
        username: String,
        password: String,
        lastUsedAt: Date = Date()
    ) {
        self.id = id
        self.playerName = playerName
        self.url = url
        self.username = username
        self.password = password
        self.lastUsedAt = lastUsedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        playerName = try container.decodeIfPresent(String.self, forKey: .playerName) ?? ""
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try container.decodeIfPresent(String.self, forKey: .password) ?? ""
        lastUsedAt = try container.decodeIfPresent(Date.self, forKey: .lastUsedAt) ?? Date()
    }
}

// MARK: - Auth ViewModel
class AuthViewModel: ObservableObject {
    @Published var isLoggedIn = false
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var credentials: XtreamCredentials?
    @Published var playlists: [PlaylistProfile] = []
    @Published var selectedPlaylistID: UUID?
    
    private enum StorageKey {
        static let savedServerURL = "savedServerURL"
        static let savedUsername = "savedUsername"
        static let savedPassword = "savedPassword"
        static let savedPlayerName = "savedPlayerName"
        static let savedPlaylistsData = "savedPlaylistsData"
        static let activePlaylistID = "activePlaylistID"
    }
    
    private static let storage = UserDefaults.standard
    
    var savedServerURL = "" {
        didSet { Self.storage.set(savedServerURL, forKey: StorageKey.savedServerURL) }
    }
    var savedUsername = "" {
        didSet { Self.storage.set(savedUsername, forKey: StorageKey.savedUsername) }
    }
    var savedPassword = "" {
        didSet { Self.storage.set(savedPassword, forKey: StorageKey.savedPassword) }
    }
    var savedPlayerName = "" {
        didSet { Self.storage.set(savedPlayerName, forKey: StorageKey.savedPlayerName) }
    }
    private var savedPlaylistsData: Data = Data() {
        didSet { Self.storage.set(savedPlaylistsData, forKey: StorageKey.savedPlaylistsData) }
    }
    private var activePlaylistIDStorage = "" {
        didSet { Self.storage.set(activePlaylistIDStorage, forKey: StorageKey.activePlaylistID) }
    }
    
    init() {
        savedServerURL = Self.storage.string(forKey: StorageKey.savedServerURL) ?? ""
        savedUsername = Self.storage.string(forKey: StorageKey.savedUsername) ?? ""
        savedPassword = Self.storage.string(forKey: StorageKey.savedPassword) ?? ""
        savedPlayerName = Self.storage.string(forKey: StorageKey.savedPlayerName) ?? ""
        savedPlaylistsData = Self.storage.data(forKey: StorageKey.savedPlaylistsData) ?? Data()
        activePlaylistIDStorage = Self.storage.string(forKey: StorageKey.activePlaylistID) ?? ""
        
        // Legacy key migration (older builds may have used generic key names)
        if savedServerURL.isEmpty { savedServerURL = Self.storage.string(forKey: "serverURL") ?? "" }
        if savedUsername.isEmpty { savedUsername = Self.storage.string(forKey: "username") ?? "" }
        if savedPassword.isEmpty { savedPassword = Self.storage.string(forKey: "password") ?? "" }
        if savedPlayerName.isEmpty { savedPlayerName = Self.storage.string(forKey: "playerName") ?? "" }
        
        loadStoredPlaylists()
        migrateLegacyCredentialsIfNeeded()
        
        if let active = resolveActivePlaylist() {
            applyPlaylist(active)
            credentials = XtreamCredentials(
                url: active.url,
                username: active.username,
                password: active.password,
                playerName: active.playerName
            )
            isLoggedIn = true
        }

        Task {
            await refreshStoredPlaylistURLsIfNeeded()
        }
    }
    
    func login(url: String, username: String, password: String, playerName: String) async {
        let cleanURL = normalize(url)
        let cleanUsername = normalize(username)
        let cleanPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPlayerName = resolvedPlayerName(playerName, username: cleanUsername)
        
        await MainActor.run {
            isLoading = true
            errorMessage = nil
        }
        
        do {
            let creds = XtreamCredentials(
                url: cleanURL,
                username: cleanUsername,
                password: cleanPassword,
                playerName: cleanPlayerName
            )
            _ = try await NetworkManager.shared.authenticate(credentials: creds)
            let resolvedURL = NetworkManager.shared.normalizeURL(cleanURL)
            let resolvedCredentials = XtreamCredentials(
                url: resolvedURL,
                username: cleanUsername,
                password: cleanPassword,
                playerName: cleanPlayerName
            )
            
            await MainActor.run {
                let profile = self.upsertPlaylist(
                    playerName: cleanPlayerName,
                    url: resolvedURL,
                    username: cleanUsername,
                    password: cleanPassword
                )
                self.applyPlaylist(profile)
                self.credentials = resolvedCredentials
                self.isLoggedIn = true
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }
    
    func switchPlaylist() {
        errorMessage = nil
        credentials = nil
        isLoggedIn = false
    }
    
    func logout() {
        switchPlaylist()
    }
    
    func selectPlaylist(_ profile: PlaylistProfile) {
        applyPlaylist(profile)
    }
    
    func deletePlaylist(_ profile: PlaylistProfile) {
        playlists.removeAll { $0.id == profile.id }
        
        if activePlaylistIDStorage == profile.id.uuidString {
            activePlaylistIDStorage = playlists.first?.id.uuidString ?? ""
        }
        if selectedPlaylistID == profile.id {
            selectedPlaylistID = playlists.first?.id
        }
        
        persistPlaylists()
    }
    
    // MARK: - Persistence
    private func loadStoredPlaylists() {
        guard !savedPlaylistsData.isEmpty else {
            playlists = []
            return
        }
        
        do {
            let decoded = try JSONDecoder().decode([PlaylistProfile].self, from: savedPlaylistsData)
            playlists = decoded.sorted { $0.lastUsedAt > $1.lastUsedAt }
        } catch {
            playlists = []
        }
    }
    
    private func persistPlaylists() {
        do {
            savedPlaylistsData = try JSONEncoder().encode(playlists)
        } catch {
            savedPlaylistsData = Data()
        }
    }
    
    private func migrateLegacyCredentialsIfNeeded() {
        guard playlists.isEmpty else { return }
        guard !savedServerURL.isEmpty, !savedUsername.isEmpty, !savedPassword.isEmpty else { return }
        
        let migrated = PlaylistProfile(
            playerName: resolvedPlayerName(savedPlayerName, username: savedUsername),
            url: savedServerURL,
            username: savedUsername,
            password: savedPassword,
            lastUsedAt: Date()
        )
        playlists = [migrated]
        activePlaylistIDStorage = migrated.id.uuidString
        selectedPlaylistID = migrated.id
        persistPlaylists()
    }
    
    // MARK: - Helpers
    private func resolveActivePlaylist() -> PlaylistProfile? {
        if let activeID = UUID(uuidString: activePlaylistIDStorage),
           let profile = playlists.first(where: { $0.id == activeID }) {
            return profile
        }
        return playlists.first
    }
    
    private func upsertPlaylist(playerName: String, url: String, username: String, password: String) -> PlaylistProfile {
        let normalizedURL = normalize(url).lowercased()
        let normalizedUsername = normalize(username).lowercased()
        
        if let idx = playlists.firstIndex(where: {
            normalize($0.url).lowercased() == normalizedURL &&
            normalize($0.username).lowercased() == normalizedUsername
        }) {
            playlists[idx].playerName = playerName
            playlists[idx].password = password
            playlists[idx].lastUsedAt = Date()
        } else {
            playlists.append(
                PlaylistProfile(
                    playerName: playerName,
                    url: url,
                    username: username,
                    password: password,
                    lastUsedAt: Date()
                )
            )
        }
        
        playlists.sort { $0.lastUsedAt > $1.lastUsedAt }
        persistPlaylists()
        
        if let existing = playlists.first(where: {
            normalize($0.url).lowercased() == normalizedURL &&
            normalize($0.username).lowercased() == normalizedUsername
        }) {
            return existing
        }
        
        return playlists.first ?? PlaylistProfile(playerName: playerName, url: url, username: username, password: password)
    }
    
    private func applyPlaylist(_ profile: PlaylistProfile) {
        savedServerURL = profile.url
        savedUsername = profile.username
        savedPassword = profile.password
        savedPlayerName = profile.playerName
        selectedPlaylistID = profile.id
        activePlaylistIDStorage = profile.id.uuidString
    }

    private func refreshStoredPlaylistURLsIfNeeded() async {
        guard !playlists.isEmpty else { return }

        var updatedPlaylists = playlists
        var didChange = false

        for index in updatedPlaylists.indices {
            let currentURL = updatedPlaylists[index].url
            let resolvedURL = await NetworkManager.shared.resolveRedirects(url: currentURL)
            let normalizedResolvedURL = NetworkManager.shared.normalizeURL(resolvedURL)

            if normalize(currentURL).caseInsensitiveCompare(normalizedResolvedURL) != .orderedSame {
                updatedPlaylists[index].url = normalizedResolvedURL
                didChange = true
            }
        }

        guard didChange else { return }

        await MainActor.run {
            let activeID = self.selectedPlaylistID ?? UUID(uuidString: self.activePlaylistIDStorage)
            self.playlists = updatedPlaylists.sorted { $0.lastUsedAt > $1.lastUsedAt }
            self.persistPlaylists()

            if let activeID, let active = self.playlists.first(where: { $0.id == activeID }) {
                self.applyPlaylist(active)
                if self.isLoggedIn {
                    self.credentials = XtreamCredentials(
                        url: active.url,
                        username: active.username,
                        password: active.password,
                        playerName: active.playerName
                    )
                }
            }
        }
    }
    
    private func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func resolvedPlayerName(_ value: String, username: String) -> String {
        let trimmed = normalize(value)
        if !trimmed.isEmpty {
            return trimmed
        }
        
        let fallback = normalize(username)
        return fallback.isEmpty ? "Playlist" : fallback
    }
}
