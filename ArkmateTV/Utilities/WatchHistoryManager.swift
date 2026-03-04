import Foundation
import Combine

// MARK: - Watch History Manager
class WatchHistoryManager: ObservableObject {
    static let shared = WatchHistoryManager()
    @Published var history: [String] = [] // Stream IDs as strings
    private let maxHistoryCount = 50
    
    init() {
        if let data = UserDefaults.standard.array(forKey: "watchHistory") as? [String] {
            history = data
        }
    }
    
    func addToHistory(_ id: String) {
        // Remove if exists (to move to top)
        history.removeAll { $0 == id }
        // Add to beginning
        history.insert(id, at: 0)
        // Limit history size
        if history.count > maxHistoryCount {
            history = Array(history.prefix(maxHistoryCount))
        }
        save()
    }
    
    func isInHistory(_ id: String) -> Bool {
        history.contains(id)
    }
    
    func clearHistory() {
        history.removeAll()
        save()
    }
    
    func save() {
        UserDefaults.standard.set(history, forKey: "watchHistory")
    }
}
