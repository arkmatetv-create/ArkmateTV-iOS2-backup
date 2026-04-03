import Foundation

// MARK: - Antigravity Network Layer
// Lightweight, robust, and debug-friendly

extension NetworkManager {
    
    // MARK: - Central Request Builder
    /// Creates a properly configured URLRequest with all IPTV-specific headers
    private func createIPTVRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        
        // 🛡️ IPTV sunucuları User-Agent olmadan genelde 403 döner
        request.setValue("IPTV Smarters Pro/2.2.2.4", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        
        return request
    }
    
    // MARK: - Series Info (Antigravity Edition)
    /// Fetches series details with robust error handling and logging
    func fetchSeriesDetails(credentials: XtreamCredentials, seriesId: Int) async throws -> (info: XtreamSeriesInfo?, episodes: [Int: [XtreamEpisode]]) {
        
        let cleanBase = normalizeURL(credentials.url)
        
        // URL Encoding - Özel karakterler için güvenli
        guard let encodedUser = credentials.username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let encodedPass = credentials.password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw NetworkError.invalidURL("Kullanıcı adı/şifre encode edilemedi")
        }
        
        let urlString = "\(cleanBase)/player_api.php?username=\(encodedUser)&password=\(encodedPass)&action=get_series_info&series_id=\(seriesId)"
        
        guard let url = URL(string: urlString) else {
            throw NetworkError.invalidURL(urlString)
        }
        
        debugLog("📡 [SERIES] Fetching: \(seriesId)")
        debugLog("🔗 [SERIES] URL: \(url.absoluteString)")
        
        let request = createIPTVRequest(url: url)
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                debugLog("❌ [SERIES] Invalid Response Type")
                throw NetworkError.serverError("Geçersiz sunucu yanıtı")
            }
            
            debugLog("🌐 [SERIES] Status: \(httpResponse.statusCode)")
            
            // Debug: Raw JSON (ilk 3000 karakter)
            if let jsonStr = String(data: data, encoding: .utf8) {
                debugLog("📦 [SERIES] Response Preview: \(jsonStr.prefix(3000))")
            }
            
            guard httpResponse.statusCode == 200 else {
                throw NetworkError.serverError("HTTP \(httpResponse.statusCode)")
            }
            
            // 🎯 Manuel JSON Parsing (Xtream API'nin tutarsızlıklarına karşı)
            return try parseSeriesResponse(data: data)
            
        } catch let urlError as URLError {
            debugLog("❌ [SERIES] URLError: \(urlError.localizedDescription) Code: \(urlError.code.rawValue)")
            throw NetworkError.serverError("Bağlantı Hatası: \(urlError.localizedDescription)")
        } catch {
            debugLog("❌ [SERIES] Error: \(error)")
            throw error
        }
    }
    
    // MARK: - Manual JSON Parser (Failsafe)
    /// Handles Xtream API quirks: empty arrays, empty objects, type mismatches
    private func parseSeriesResponse(data: Data) throws -> (info: XtreamSeriesInfo?, episodes: [Int: [XtreamEpisode]]) {
        
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            debugLog("❌ [PARSE] JSON Serialization failed")
            throw NetworkError.decodingError
        }
        
        // 1. Parse Info
        var info: XtreamSeriesInfo? = nil
        if let infoDict = json["info"] as? [String: Any] {
            info = XtreamSeriesInfo(
                name: infoDict["name"] as? String,
                cover: infoDict["cover"] as? String ?? infoDict["cover_big"] as? String,
                plot: infoDict["plot"] as? String ?? infoDict["description"] as? String,
                cast: infoDict["cast"] as? String,
                director: infoDict["director"] as? String,
                genre: infoDict["genre"] as? String,
                releaseDate: infoDict["releaseDate"] as? String ?? infoDict["release_date"] as? String,
                rating: parseRating(infoDict["rating"]),
                backdropPath: infoDict["backdrop_path"] as? String ?? infoDict["backdrop"] as? String
            )
        }
        
        // 2. Parse Episodes (The tricky part!)
        var episodesBySeason: [Int: [XtreamEpisode]] = [:]
        
        if let episodesData = json["episodes"] {
            // Xtream bazen episodes'u {} (boş dict) veya [] (boş array) döner
            
            if let episodesDict = episodesData as? [String: Any] {
                // Normal case: {"1": [...], "2": [...]}
                for (seasonKey, seasonData) in episodesDict {
                    guard let seasonNum = Int(seasonKey),
                          let episodeArray = seasonData as? [[String: Any]] else {
                        debugLog("⚠️ [PARSE] Skipping invalid season: \(seasonKey)")
                        continue
                    }
                    
                    let episodes = episodeArray.compactMap { parseEpisode($0, fallbackSeason: seasonNum) }
                    episodesBySeason[seasonNum] = episodes.sorted { $0.episodeNum < $1.episodeNum }
                    debugLog("🟢 [PARSE] Season \(seasonNum): \(episodes.count) episodes")
                }
            } else if episodesData is [Any] {
                // Edge case: Boş array [] geldi
                debugLog("⚠️ [PARSE] Episodes is an empty array")
            } else {
                debugLog("⚠️ [PARSE] Episodes has unknown type: \(type(of: episodesData))")
            }
        } else {
            debugLog("⚠️ [PARSE] No 'episodes' key in response")
        }
        
        return (info, episodesBySeason)
    }
    
    // MARK: - Episode Parser
    private func parseEpisode(_ dict: [String: Any], fallbackSeason: Int) -> XtreamEpisode? {
        func stringValue(_ value: Any?) -> String? {
            if let str = value as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return str
            }
            if let int = value as? Int {
                return String(int)
            }
            if let double = value as? Double {
                return String(Int(double))
            }
            return nil
        }

        let infoDict = dict["info"] as? [String: Any]

        // ID can arrive as id / stream_id / episode_id and can be Int/String
        let id = stringValue(dict["id"])
            ?? stringValue(dict["stream_id"])
            ?? stringValue(dict["episode_id"])
            ?? UUID().uuidString
        
        let title = stringValue(dict["title"])
            ?? stringValue(dict["name"])
            ?? stringValue(infoDict?["title"])
            ?? "Bölüm"
        
        let ext = (stringValue(dict["container_extension"]) ?? "mp4")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".", with: "")
            .lowercased()
        
        // Season/Episode Number (can be Int or String)
        let season: Int
        if let s = dict["season"] as? Int { season = s }
        else if let s = dict["season"] as? String { season = Int(s) ?? fallbackSeason }
        else { season = fallbackSeason }
        
        let episodeNum: Int
        if let e = dict["episode_num"] as? Int { episodeNum = e }
        else if let e = dict["episode_num"] as? String { episodeNum = Int(e) ?? 0 }
        else { episodeNum = 0 }
        
        let duration = stringValue(dict["duration"])
            ?? stringValue(dict["duration_secs"])
            ?? stringValue(infoDict?["duration"])
            ?? stringValue(infoDict?["duration_secs"])
        
        // Plot Parsing (Try various keys)
        var plot = stringValue(dict["plot"])
            ?? stringValue(dict["description"])
            ?? stringValue(dict["info"])
            ?? stringValue(infoDict?["plot"])
            ?? stringValue(infoDict?["description"])
            ?? stringValue(infoDict?["info"])
        
        // Debug Episode parsing for plot
        // debugLog("🛠️ Parse Ep: \(title) - Info: \(dict["info"] ?? "nil"), Plot: \(dict["plot"] ?? "nil"), Desc: \(dict["description"] ?? "nil") -> Result: \(plot?.prefix(20) ?? "nil")")
        
        // Decode base64 description if needed
        if let currentPlot = plot, let data = Data(base64Encoded: currentPlot), let decoded = String(data: data, encoding: .utf8) {
            plot = decoded
        }
        
        let rating = parseRating(dict["rating"])
        
        return XtreamEpisode(
            id: id,
            title: title,
            containerExtension: ext,
            season: season,
            episodeNum: episodeNum,
            duration: duration,
            plot: plot,
            rating: rating
        )
    }
    
    // MARK: - Rating Parser
    private func parseRating(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if let str = value as? String, !str.isEmpty, str != "0" { return str }
        if let num = value as? Double, num > 0 { return String(format: "%.1f", num) }
        if let num = value as? Int, num > 0 { return "\(num)" }
        return nil
    }
}
