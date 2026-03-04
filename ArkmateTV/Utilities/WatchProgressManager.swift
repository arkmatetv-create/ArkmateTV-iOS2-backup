import Foundation
import Combine

// MARK: - Watch Progress Manager
class WatchProgressManager: ObservableObject {
    static let shared = WatchProgressManager()
    
    // Stores: "streamId" -> WatchProgress
    @Published var progress: [String: WatchProgress] = [:]
    
    struct WatchProgress: Codable {
        var currentTime: Double
        var duration: Double
        var lastSeason: Int?
        var lastEpisode: Int?
        var lastUpdated: Date
    }
    
    init() {
        if let data = UserDefaults.standard.data(forKey: "watchProgress"),
           let decoded = try? JSONDecoder().decode([String: WatchProgress].self, from: data) {
            progress = decoded
        }
    }
    
    func saveProgress(streamId: String, time: Double, duration: Double, season: Int? = nil, episode: Int? = nil) {
        progress[streamId] = WatchProgress(
            currentTime: time,
            duration: duration,
            lastSeason: season,
            lastEpisode: episode,
            lastUpdated: Date()
        )
        save()
    }
    
    func getProgress(streamId: String) -> WatchProgress? {
        return progress[streamId]
    }
    
    func getResumeTime(streamId: String) -> Double? {
        guard let prog = progress[streamId], prog.currentTime > 30 else { return nil }
        // Only return if not near the end
        if prog.duration > 0 && prog.currentTime < (prog.duration - 60) {
            return prog.currentTime
        }
        return nil
    }
    
    func clearProgress(streamId: String) {
        progress.removeValue(forKey: streamId)
        save()
    }
    
    func save() {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data, forKey: "watchProgress")
        }
    }
}
