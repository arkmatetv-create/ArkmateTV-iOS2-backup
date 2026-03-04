import Foundation

// MARK: - EPG Program Model
struct EPGProgram: Codable, Identifiable, Hashable {
    let id: String
    let start: Date
    let end: Date
    let title: String
    let description: String?
    
    var timeRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: start)) - \(formatter.string(from: end))"
    }
    
    var isNowPlaying: Bool {
        let now = Date()
        return start <= now && end > now
    }
    
    var isCurrentlyPlaying: Bool { isNowPlaying }
    
    static func from(_ dict: [String: Any]) -> EPGProgram? {
        // Parse ID
        guard let id = dict["id"] as? String ?? (dict["id"] as? Int).map(String.init) else { 
            print("⚠️ [EPG Parse] Missing ID")
            return nil 
        }
        
        // Parse and decode title (may be base64)
        var title = dict["title"] as? String ?? ""
        if let data = Data(base64Encoded: title), let decoded = String(data: data, encoding: .utf8) {
            title = decoded
        }
        if title.isEmpty { title = "Program" }
        
        // Parse description (may be base64)
        var desc = dict["desc"] as? String ?? dict["description"] as? String
        if let descStr = desc, let data = Data(base64Encoded: descStr), let decoded = String(data: data, encoding: .utf8) {
            desc = decoded
        }
        
        // Date parser supporting multiple formats
        let parseDate: (Any?) -> Date? = { value in
            // Unix timestamp as Int
            if let timestamp = value as? Int {
                return Date(timeIntervalSince1970: TimeInterval(timestamp))
            }
            // Unix timestamp as String
            if let timestampStr = value as? String, let ts = Double(timestampStr) {
                return Date(timeIntervalSince1970: ts)
            }
            // String date format: "2026-01-05 20:00:00"
            if let dateStr = value as? String {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
                formatter.timeZone = TimeZone.current
                if let date = formatter.date(from: dateStr) {
                    return date
                }
            }
            return nil
        }
        
        // Try start_timestamp first, then start
        let startDate = parseDate(dict["start_timestamp"]) ?? parseDate(dict["start"])
        let endDate = parseDate(dict["stop_timestamp"]) ?? parseDate(dict["end"]) ?? parseDate(dict["stop"])
        
        // Debug
        print("🔍 [EPG Parse] '\(title)' - startTS: \(dict["start_timestamp"] ?? "nil"), start: \(dict["start"] ?? "nil"), parsed: \(startDate?.description ?? "nil")")
        
        guard let start = startDate, let end = endDate else {
            print("⚠️ [EPG Parse] Invalid dates for '\(title)': startTS=\(dict["start_timestamp"] ?? "nil"), start=\(dict["start"] ?? "nil")")
            return nil
        }
        
        return EPGProgram(id: id, start: start, end: end, title: title, description: desc)
    }
}

