import Foundation

// MARK: - Series Episode Model (Robust Parsing)
struct SeriesEpisode: Identifiable {
    let id = UUID() // For SwiftUI Identifiable - always unique
    let streamId: String // Actual API ID for playback URL
    let title: String
    let plot: String?
    let containerExtension: String
    let season: Int
    let episodeNum: Int
    let duration: String?
    
    /// Robust initializer - NEVER returns nil, always creates an episode
    init(json: [String: Any], fallbackSeason: Int = 1) {
        // === STREAM ID PARSING ===
        self.streamId = Self.parseId(json["id"]) 
            ?? Self.parseId(json["stream_id"]) 
            ?? Self.parseId(json["episode_id"]) 
            ?? "0"
        
        // === TITLE ===
        self.title = json["title"] as? String 
            ?? json["name"] as? String 
            ?? "Bölüm \(Self.parseInt(json["episode_num"], defaultVal: 1))"
        
        // === PLOT/INFO ===
        self.plot = json["plot"] as? String 
            ?? json["info"] as? String 
            ?? json["description"] as? String 
            ?? json["overview"] as? String
        
        // === CONTAINER EXTENSION ===
        self.containerExtension = json["container_extension"] as? String 
            ?? json["extension"] as? String 
            ?? "mkv"
        
        // === SEASON ===
        self.season = Self.parseInt(json["season"], defaultVal: fallbackSeason)
        
        // === EPISODE NUMBER ===
        self.episodeNum = Self.parseInt(json["episode_num"], defaultVal: 1)
            .nonZero ?? Self.parseInt(json["episode"], defaultVal: 1)
        
        // === DURATION ===
        self.duration = json["duration"] as? String 
            ?? json["duration_secs"] as? String 
            ?? json["runtime"] as? String
    }
    
    // === HELPER: Parse any type to String ID ===
    private static func parseId(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if let str = value as? String, !str.isEmpty { return str }
        if let num = value as? Int { return String(num) }
        if let num = value as? Double { return String(Int(num)) }
        if let num = value as? NSNumber { return num.stringValue }
        return nil
    }
    
    // === HELPER: Parse any type to Int ===
    private static func parseInt(_ value: Any?, defaultVal: Int) -> Int {
        guard let value = value else { return defaultVal }
        if let i = value as? Int { return i }
        if let s = value as? String { return Int(s) ?? defaultVal }
        if let d = value as? Double { return Int(d) }
        if let n = value as? NSNumber { return n.intValue }
        return defaultVal
    }
}

// Helper extension
extension Int {
    var nonZero: Int? { self > 0 ? self : nil }
}
