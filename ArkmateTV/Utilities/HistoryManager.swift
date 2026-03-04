import SwiftUI
import Combine

// MARK: - History Manager
// Tracks recently watched streams (Live, Movies, Series)
class HistoryManager: ObservableObject {
    static let shared = HistoryManager()
    
    @Published var liveHistory: [Int] = []      // Stream IDs
    @Published var movieHistory: [Int] = []     // Stream IDs
    @Published var seriesHistory: [Int] = []    // Series IDs
    
    private let maxItems = 5
    private let userDefaults = UserDefaults.standard
    
    private init() {
        loadFromStorage()
    }
    
    // MARK: - Add to History
    func addLive(_ streamId: Int) {
        addToHistory(id: streamId, list: &liveHistory, key: "liveHistory")
    }
    
    func addMovie(_ streamId: Int) {
        addToHistory(id: streamId, list: &movieHistory, key: "movieHistory")
    }
    
    func addSeries(_ seriesId: Int) {
        addToHistory(id: seriesId, list: &seriesHistory, key: "seriesHistory")
    }
    
    private func addToHistory(id: Int, list: inout [Int], key: String) {
        // Remove if already exists (to move to front)
        list.removeAll { $0 == id }
        // Insert at beginning
        list.insert(id, at: 0)
        // Keep only last N items
        if list.count > maxItems {
            list = Array(list.prefix(maxItems))
        }
        // Save
        userDefaults.set(list, forKey: key)
    }
    
    // MARK: - Get History
    func getLiveHistory() -> [Int] {
        return liveHistory
    }
    
    func getMovieHistory() -> [Int] {
        return movieHistory
    }
    
    func getSeriesHistory() -> [Int] {
        return seriesHistory
    }
    
    // MARK: - Check if in history
    func isInLiveHistory(_ streamId: Int) -> Bool {
        return liveHistory.contains(streamId)
    }
    
    func isInMovieHistory(_ streamId: Int) -> Bool {
        return movieHistory.contains(streamId)
    }
    
    func isInSeriesHistory(_ seriesId: Int) -> Bool {
        return seriesHistory.contains(seriesId)
    }
    
    // MARK: - Clear
    func clearAll() {
        liveHistory = []
        movieHistory = []
        seriesHistory = []
        userDefaults.removeObject(forKey: "liveHistory")
        userDefaults.removeObject(forKey: "movieHistory")
        userDefaults.removeObject(forKey: "seriesHistory")
    }
    
    // MARK: - Storage
    private func loadFromStorage() {
        liveHistory = userDefaults.array(forKey: "liveHistory") as? [Int] ?? []
        movieHistory = userDefaults.array(forKey: "movieHistory") as? [Int] ?? []
        seriesHistory = userDefaults.array(forKey: "seriesHistory") as? [Int] ?? []
    }
}
