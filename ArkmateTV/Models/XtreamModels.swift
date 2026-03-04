import Foundation

// MARK: - Credentials
struct XtreamCredentials: Codable {
    var url: String
    var username: String
    var password: String
    var playerName: String?

    init(url: String, username: String, password: String, playerName: String? = nil) {
        self.url = url
        self.username = username
        self.password = password
        self.playerName = playerName
    }
}

// MARK: - Login Response
struct XtreamLoginResponse: Codable {
    let userInfo: XtreamUserInfo
    let serverInfo: XtreamServerInfo
    enum CodingKeys: String, CodingKey {
        case userInfo = "user_info"
        case serverInfo = "server_info"
    }
}

struct XtreamUserInfo: Codable {
    let username, status, activeCons, isTrial: String
    let expDate: String?
    enum CodingKeys: String, CodingKey {
        case username, status
        case activeCons = "active_cons"
        case isTrial = "is_trial"
        case expDate = "exp_date"
    }
}

struct XtreamServerInfo: Codable {
    let url, port, httpsPort, serverProtocol: String
    enum CodingKeys: String, CodingKey {
        case url, port
        case httpsPort = "https_port"
        case serverProtocol = "server_protocol"
    }
}

// MARK: - Category
struct XtreamCategory: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let parentId: Int
    enum CodingKeys: String, CodingKey {
        case id = "category_id"
        case name = "category_name"
        case parentId = "parent_id"
    }
}

// MARK: - Stream
struct XtreamStream: Codable, Identifiable, Hashable, Equatable {
    let streamId: Int?
    let seriesId: Int?
    let name: String
    let streamType: String?
    let streamIcon: String?
    let cover: String?
    let plot: String?
    let containerExtension: String?
    let categoryId: String?
    let epgChannelId: String?
    
    var id: Int { return streamId ?? seriesId ?? 0 }
    var type: StreamType {
        // Check seriesId first (for series loaded from API)
        if seriesId != nil { return .series }
        // Check streamType string (for manually created streams like episode playback)
        if streamType == "series" { return .series }
        if streamType == "movie" { return .movie }
        return .live
    }
    
    enum StreamType { case live, movie, series }
    
    enum CodingKeys: String, CodingKey {
        case name
        case streamId = "stream_id"
        case seriesId = "series_id"
        case streamType = "stream_type"
        case streamIcon = "stream_icon"
        case cover
        case plot
        case containerExtension = "container_extension"
        case categoryId = "category_id"
        case epgChannelId = "epg_channel_id"
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        streamType = try container.decodeIfPresent(String.self, forKey: .streamType)
        streamIcon = try container.decodeIfPresent(String.self, forKey: .streamIcon)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
        plot = try container.decodeIfPresent(String.self, forKey: .plot)
        containerExtension = try container.decodeIfPresent(String.self, forKey: .containerExtension)
        categoryId = try container.decodeIfPresent(String.self, forKey: .categoryId)
        epgChannelId = try container.decodeIfPresent(String.self, forKey: .epgChannelId)
        
        // Handle streamId (Int or String)
        if let idInt = try? container.decodeIfPresent(Int.self, forKey: .streamId) {
            streamId = idInt
        } else if let idStr = try? container.decodeIfPresent(String.self, forKey: .streamId) {
            streamId = Int(idStr)
        } else {
            streamId = nil
        }
        
        // Handle seriesId (Int or String)
        if let idInt = try? container.decodeIfPresent(Int.self, forKey: .seriesId) {
            seriesId = idInt
        } else if let idStr = try? container.decodeIfPresent(String.self, forKey: .seriesId) {
            seriesId = Int(idStr)
        } else {
            seriesId = nil
        }
    }
    
    // Manual init for creating streams programmatically
    init(streamId: Int?, seriesId: Int? = nil, name: String, streamType: String? = nil, streamIcon: String? = nil, cover: String? = nil, plot: String? = nil, containerExtension: String? = nil, categoryId: String? = nil, epgChannelId: String? = nil) {
        self.streamId = streamId
        self.seriesId = seriesId
        self.name = name
        self.streamType = streamType
        self.streamIcon = streamIcon
        self.cover = cover
        self.plot = plot
        self.containerExtension = containerExtension
        self.categoryId = categoryId
        self.epgChannelId = epgChannelId
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(streamId, forKey: .streamId)
        try container.encodeIfPresent(seriesId, forKey: .seriesId)
        try container.encodeIfPresent(streamType, forKey: .streamType)
        try container.encodeIfPresent(streamIcon, forKey: .streamIcon)
        try container.encodeIfPresent(cover, forKey: .cover)
        try container.encodeIfPresent(plot, forKey: .plot)
        try container.encodeIfPresent(containerExtension, forKey: .containerExtension)
        try container.encodeIfPresent(categoryId, forKey: .categoryId)
        try container.encodeIfPresent(epgChannelId, forKey: .epgChannelId)
    }
    
    var posterImage: String? { return cover ?? streamIcon }
    
    static func == (lhs: XtreamStream, rhs: XtreamStream) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Movie Detail
struct XtreamMovieDetail {
    let streamId: Int
    let name: String
    let plot: String?
    let cast: String?
    let director: String?
    let genre: String?
    let releaseDate: String?
    let rating: String?
    let duration: String?
    let backdrop: String?
    let poster: String?
    let containerExtension: String?
    
    static func from(_ json: [String: Any]) -> XtreamMovieDetail {
        let info = json["info"] as? [String: Any] ?? [:]
        let movieData = json["movie_data"] as? [String: Any] ?? [:]
        
        func getString(_ keys: [String], from dicts: [[String: Any]]) -> String? {
            for dict in dicts {
                for key in keys {
                    if let value = dict[key] as? String, !value.isEmpty {
                        return value
                    }
                }
            }
            return nil
        }
        
        var streamId = 0
        if let sid = movieData["stream_id"] as? Int {
            streamId = sid
        } else if let sidStr = movieData["stream_id"] as? String, let sid = Int(sidStr) {
            streamId = sid
        } else if let sid = info["stream_id"] as? Int {
            streamId = sid
        } else if let sidStr = info["stream_id"] as? String, let sid = Int(sidStr) {
            streamId = sid
        }
        
        let name = getString(["name", "title", "o_name"], from: [info, movieData]) ?? "Film"
        let plot = getString(["plot", "description", "info", "overview"], from: [info, movieData])
        let cast = getString(["cast", "actors", "actor"], from: [info, movieData])
        let director = getString(["director", "directors"], from: [info, movieData])
        let genre = getString(["genre", "genres", "category"], from: [info, movieData])
        let releaseDate = getString(["releasedate", "release_date", "year", "releaseDate"], from: [info, movieData])
        let duration = getString(["duration", "runtime", "length", "duration_secs"], from: [info, movieData])
        let backdrop = getString(["backdrop_path", "cover_big", "backdrop", "fanart"], from: [info, movieData])
        let poster = getString(["movie_image", "cover", "stream_icon", "poster", "icon", "logo"], from: [info, movieData])
        let ext = getString(["container_extension", "extension"], from: [movieData, info]) ?? "mp4"
        let rating = parseRating(info["rating"] ?? movieData["rating"] ?? info["rating_5based"] ?? movieData["rating_5based"])
        
        return XtreamMovieDetail(
            streamId: streamId, name: name, plot: plot, cast: cast, director: director,
            genre: genre, releaseDate: releaseDate, rating: rating, duration: duration,
            backdrop: backdrop, poster: poster, containerExtension: ext
        )
    }
    
    private static func parseRating(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && trimmed != "0" && trimmed != "0.0" { return trimmed }
        }
        if let num = value as? Double, num > 0 { return String(format: "%.1f", num) }
        if let num = value as? Int, num > 0 { return "\(num)" }
        if let num = value as? NSNumber { let d = num.doubleValue; if d > 0 { return String(format: "%.1f", d) } }
        return nil
    }
}

// MARK: - Short EPG
struct XtreamShortEPG {
    let channelId: String
    let programs: [EPGProgram]
    
    var currentProgram: EPGProgram? {
        let now = Date()
        return programs.first { $0.start <= now && $0.end > now }
    }
    
    var nextProgram: EPGProgram? {
        let now = Date()
        return programs.first { $0.start > now }
    }
    
    static func from(_ json: [String: Any]) -> XtreamShortEPG? {
        guard let listings = json["epg_listings"] as? [[String: Any]] else { return nil }
        
        let programs = listings.compactMap { dict -> EPGProgram? in
            guard let id = dict["id"] as? String ?? (dict["id"] as? Int).map(String.init) else { return nil }
            
            var title = dict["title"] as? String ?? ""
            if let data = Data(base64Encoded: title), let decoded = String(data: data, encoding: .utf8) {
                title = decoded
            }
            
            var desc = dict["description"] as? String
            if let d = desc, let data = Data(base64Encoded: d), let decoded = String(data: data, encoding: .utf8) {
                desc = decoded
            }
            
            let parseDate: (Any?) -> Date = { value in
                if let ts = value as? Int { return Date(timeIntervalSince1970: TimeInterval(ts)) }
                if let str = value as? String, let ts = Double(str) { return Date(timeIntervalSince1970: ts) }
                return Date.distantPast
            }
            
            let start = parseDate(dict["start_timestamp"] ?? dict["start"])
            let end = parseDate(dict["stop_timestamp"] ?? dict["end"] ?? dict["stop"])
            
            if start == Date.distantPast { return nil }
            
            return EPGProgram(id: id, start: start, end: end, title: title, description: desc)
        }
        
        return XtreamShortEPG(channelId: "", programs: programs)
    }
}
