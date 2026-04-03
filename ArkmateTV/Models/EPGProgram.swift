import Foundation

// MARK: - EPG Program Model
struct EPGProgram: Codable, Identifiable, Hashable {
    let id: String
    let start: Date
    let end: Date
    let title: String
    let description: String?

    private static let timeRangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let serverDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone.current
        return formatter
    }()
    
    var timeRange: String {
        "\(Self.timeRangeFormatter.string(from: start)) - \(Self.timeRangeFormatter.string(from: end))"
    }
    
    var isNowPlaying: Bool {
        let now = Date()
        return start <= now && end > now
    }
    
    var isCurrentlyPlaying: Bool { isNowPlaying }
    
    static func from(_ dict: [String: Any]) -> EPGProgram? {
        // Parse ID
        guard let id = dict["id"] as? String ?? (dict["id"] as? Int).map(String.init) else {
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
        
        let parseDate: (Any?) -> Date? = { value in
            if let timestamp = value as? Int {
                return Date(timeIntervalSince1970: TimeInterval(timestamp))
            }
            if let timestampStr = value as? String, let ts = Double(timestampStr) {
                return Date(timeIntervalSince1970: ts)
            }
            if let dateStr = value as? String {
                if let date = Self.serverDateFormatter.date(from: dateStr) {
                    return date
                }
            }
            return nil
        }
        
        let startDate = parseDate(dict["start_timestamp"]) ?? parseDate(dict["start"])
        let endDate = parseDate(dict["stop_timestamp"]) ?? parseDate(dict["end"]) ?? parseDate(dict["stop"])

        guard let start = startDate, let end = endDate else {
            debugLog("⚠️ [EPG Parse] Invalid dates for '\(title)': startTS=\(dict["start_timestamp"] ?? "nil"), start=\(dict["start"] ?? "nil")")
            return nil
        }
        
        return EPGProgram(id: id, start: start, end: end, title: title, description: desc)
    }
}
