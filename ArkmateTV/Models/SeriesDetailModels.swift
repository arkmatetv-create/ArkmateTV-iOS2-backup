import Foundation

// MARK: - Series Info Model
struct XtreamSeriesInfo {
    let name: String?
    let cover: String?
    let plot: String?
    let cast: String?
    let director: String?
    let genre: String?
    let releaseDate: String?
    let rating: String?
    let backdropPath: String?
}

// MARK: - Episode Model
struct XtreamEpisode: Identifiable, Hashable {
    let id: String
    let title: String
    let containerExtension: String
    let season: Int
    let episodeNum: Int
    let duration: String?
    let plot: String?
    let rating: String?
    
    // Hashable conformance
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: XtreamEpisode, rhs: XtreamEpisode) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Safe Episodes Wrapper (Unused if using manual parsing, but kept for reference)
enum SafeEpisodes: Decodable {
    case dict([String: [FailsafeEpisode]])
    case array([FailsafeEpisode])
    case empty
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if let dict = try? container.decode([String: [FailsafeEpisode]].self) {
            self = .dict(dict)
            return
        }
        
        if let array = try? container.decode([FailsafeEpisode].self) {
            self = .array(array)
            return
        }
        
        self = .empty
    }
}

// MARK: - Failsafe Episode (for Codable path)
struct FailsafeEpisode: Decodable, Identifiable {
    let id: String
    let title: String
    let containerExtension: String
    let season: Int
    let episodeNum: Int
    let duration: String?
    
    enum CodingKeys: String, CodingKey {
        case id, title, season, duration
        case containerExtension = "container_extension"
        case episodeNum = "episode_num"
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        
        // ID
        if let idStr = try? c.decode(String.self, forKey: .id) {
            id = idStr
        } else if let idInt = try? c.decode(Int.self, forKey: .id) {
            id = String(idInt)
        } else {
            id = UUID().uuidString
        }
        
        title = (try? c.decode(String.self, forKey: .title)) ?? "Bölüm"
        containerExtension = (try? c.decode(String.self, forKey: .containerExtension)) ?? "mp4"
        
        if let s = try? c.decode(Int.self, forKey: .season) { season = s }
        else if let sStr = try? c.decode(String.self, forKey: .season) { season = Int(sStr) ?? 0 }
        else { season = 0 }
        
        if let e = try? c.decode(Int.self, forKey: .episodeNum) { episodeNum = e }
        else if let eStr = try? c.decode(String.self, forKey: .episodeNum) { episodeNum = Int(eStr) ?? 0 }
        else { episodeNum = 0 }
        
        duration = try? c.decode(String.self, forKey: .duration)
    }
}
