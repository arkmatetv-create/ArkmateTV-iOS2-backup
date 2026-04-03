import Foundation

// MARK: - Network Error
enum NetworkError: Error, LocalizedError {
    case invalidURL(String), noData, decodingError, serverError(String)
    var errorDescription: String? {
        switch self {
        case .invalidURL(let url): return "URL: \(url)"
        case .noData: return "Veri yok"
        case .decodingError: return "Format hatası"
        case .serverError(let msg): return msg
        }
    }
}

// MARK: - Network Manager
class NetworkManager {
    static let shared = NetworkManager()
    private static let redirectCacheStorageKey = "resolvedURLRedirectCache"
    private static let storage = UserDefaults.standard
    
    // URLSession with optimized configuration
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()
    
    private init() {}

    func defaultIPTVHTTPHeaders() -> [String: String] {
        [
            "User-Agent": "IPTV Smarters Pro/2.2.2.4",
            "Accept": "application/json",
            "Accept-Encoding": "gzip, deflate"
        ]
    }
    
    // MARK: - URL Resolution
    func resolveRedirects(url: String) async -> String {
        let cleanUrl = sanitizeURLString(url)
        
        if let cached = cachedResolvedURL(forSanitizedURL: cleanUrl) {
            return cached
        }
        
        let isShortener = isKnownShortener(cleanUrl)
        
        if !isShortener { return cleanUrl }
        
        guard let testUrl = URL(string: cleanUrl) else { return cleanUrl }
        
        debugLog("🔍 Resolving redirect for: \(cleanUrl)")
        
        do {
            var request = URLRequest(url: testUrl)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 10
            
            let (_, response) = try await session.data(for: request)
            if let httpResponse = response as? HTTPURLResponse,
               let finalUrl = httpResponse.url?.absoluteString,
               finalUrl != cleanUrl {
                debugLog("✅ Resolved: \(cleanUrl) -> \(finalUrl)")
                let resolved = sanitizeURLString(finalUrl)
                storeResolvedURL(resolved, for: cleanUrl)
                return resolved
            }
        } catch {
            debugLog("⚠️ Resolution skipped: \(error.localizedDescription)")
        }
        
        return cleanUrl
    }
    
    func normalizeURL(_ urlString: String) -> String {
        let cleanURL = sanitizeURLString(urlString)
        if let cached = cachedResolvedURL(forSanitizedURL: cleanURL) {
            return cached
        }
        return cleanURL
    }
    
    // MARK: - Authentication
    func authenticate(credentials: XtreamCredentials) async throws -> XtreamLoginResponse {
        let resolvedUrl = await resolveRedirects(url: credentials.url)
        let resolvedCredentials = XtreamCredentials(url: resolvedUrl, username: credentials.username, password: credentials.password)
        
        guard let url = buildURL(base: resolvedUrl, credentials: resolvedCredentials) else {
            throw NetworkError.invalidURL(credentials.url)
        }
        let (data, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw NetworkError.serverError("Giriş başarısız")
        }
        return try JSONDecoder().decode(XtreamLoginResponse.self, from: data)
    }
    
    // MARK: - Fetch Methods
    func fetchLiveCategories(credentials: XtreamCredentials) async throws -> [XtreamCategory] {
        try await performRequest(credentials: credentials, action: "get_live_categories")
    }
    
    func fetchLiveStreams(credentials: XtreamCredentials) async throws -> [XtreamStream] {
        try await performRequest(credentials: credentials, action: "get_live_streams")
    }
    
    func fetchVodCategories(credentials: XtreamCredentials) async throws -> [XtreamCategory] {
        try await performRequest(credentials: credentials, action: "get_vod_categories")
    }
    
    func fetchVodStreams(credentials: XtreamCredentials) async throws -> [XtreamStream] {
        try await performRequest(credentials: credentials, action: "get_vod_streams")
    }
    
    func fetchSeriesCategories(credentials: XtreamCredentials) async throws -> [XtreamCategory] {
        try await performRequest(credentials: credentials, action: "get_series_categories")
    }
    
    func fetchSeries(credentials: XtreamCredentials) async throws -> [XtreamStream] {
        try await performRequest(credentials: credentials, action: "get_series")
    }
    
    // MARK: - EPG
    func fetchEPG(credentials: XtreamCredentials, streamId: Int) async throws -> [EPGProgram] {
        let cleanBase = normalizeURL(credentials.url)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return [] }
        components.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password),
            URLQueryItem(name: "action", value: "get_short_epg"),
            URLQueryItem(name: "stream_id", value: String(streamId))
        ]
        guard let url = components.url else { return [] }
        
        do {
            let request = buildIPTVRequest(url: url)
            let (data, _) = try await session.data(for: request)

            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let listings = json["epg_listings"] as? [[String: Any]] {
                return listings.compactMap { EPGProgram.from($0) }
            }
        } catch {
            debugLog("❌ [EPG] fetch error for stream \(streamId): \(error)")
        }
        return []
    }
    
    func fetchShortEPG(credentials: XtreamCredentials, streamId: Int) async -> XtreamShortEPG? {
        let cleanBase = normalizeURL(credentials.url)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password),
            URLQueryItem(name: "action", value: "get_short_epg"),
            URLQueryItem(name: "stream_id", value: String(streamId))
        ]
        guard let url = components.url else { return nil }
        
        do {
            let request = buildIPTVRequest(url: url)
            let (data, _) = try await session.data(for: request)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return XtreamShortEPG.from(json)
            }
        } catch {
            debugLog("Short EPG fetch error: \(error)")
        }
        return nil
    }
    
    // MARK: - Movie/Series Info
    func fetchMovieDetail(credentials: XtreamCredentials, vodId: Int) async -> XtreamMovieDetail? {
        let cleanBase = normalizeURL(credentials.url)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password),
            URLQueryItem(name: "action", value: "get_vod_info"),
            URLQueryItem(name: "vod_id", value: String(vodId))
        ]
        guard let url = components.url else { return nil }
        
        do {
            let request = buildIPTVRequest(url: url)
            let (data, _) = try await session.data(for: request)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return XtreamMovieDetail.from(json)
            }
        } catch {
            debugLog("❌ Movie Detail fetch error: \(error.localizedDescription)")
        }
        return nil
    }
    
    // Fetch raw movie info as dictionary (for MovieDetailView)
    func fetchMovieInfo(credentials: XtreamCredentials, vodId: Int) async throws -> [String: Any]? {
        let cleanBase = normalizeURL(credentials.url)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password),
            URLQueryItem(name: "action", value: "get_vod_info"),
            URLQueryItem(name: "vod_id", value: String(vodId))
        ]
        guard let url = components.url else { return nil }
        
        let request = buildIPTVRequest(url: url)
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
        
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            debugLog("📽️ [MOVIE INFO] Loaded for vodId: \(vodId)")
            return json
        }
        return nil
    }
    
    func fetchSeriesInfo(credentials: XtreamCredentials, seriesId: Int) async throws -> [String: Any] {
        let cleanBase = normalizeURL(credentials.url)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return [:] }
        components.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password),
            URLQueryItem(name: "action", value: "get_series_info"),
            URLQueryItem(name: "series_id", value: String(seriesId))
        ]
        guard let url = components.url else { return [:] }
        
        do {
            let request = buildIPTVRequest(url: url)
            let (data, _) = try await session.data(for: request)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                debugLog("📺 Series Info Response (Keys): \(json.keys)")
                if let eps = json["episodes"] as? [String: Any] {
                    debugLog("📺 Episodes Keys: \(eps.keys)")
                }
                return json
            }
        } catch {
            debugLog("❌ Series fetch error: \(error)")
        }
        return [:]
    }
    
    // MARK: - Stream URL Builder
    func buildStreamURL(stream: XtreamStream, credentials: XtreamCredentials) -> URL? {
        let cleanBase = normalizeURL(credentials.url)
        let pathAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let encodedUser = credentials.username.addingPercentEncoding(withAllowedCharacters: pathAllowed),
              let encodedPass = credentials.password.addingPercentEncoding(withAllowedCharacters: pathAllowed) else { return nil }
        
        var streamURLString = ""
        switch stream.type {
        case .series:
            let ext = normalizedContainerExtension(stream.containerExtension, fallback: "mp4")
            streamURLString = "\(cleanBase)/series/\(encodedUser)/\(encodedPass)/\(stream.id).\(ext)"
        case .movie:
            let ext = normalizedContainerExtension(stream.containerExtension, fallback: "mp4")
            streamURLString = "\(cleanBase)/movie/\(encodedUser)/\(encodedPass)/\(stream.id).\(ext)"
        case .live:
            #if targetEnvironment(simulator)
            // Simulator AVPlayer is significantly more reliable on HLS playlists.
            streamURLString = "\(cleanBase)/live/\(encodedUser)/\(encodedPass)/\(stream.id).m3u8"
            #else
            // Device VLC path uses MPEG-TS for low-latency live playback.
            streamURLString = "\(cleanBase)/live/\(encodedUser)/\(encodedPass)/\(stream.id).ts"
            #endif
        }
        debugLog("🎬 Stream URL: \(streamURLString)")
        return URL(string: streamURLString)
    }
    
    // MARK: - Private Helpers
    private func buildIPTVRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        defaultIPTVHTTPHeaders().forEach { header, value in
            request.setValue(value, forHTTPHeaderField: header)
        }
        return request
    }

    private func normalizedContainerExtension(_ value: String?, fallback: String) -> String {
        let cleaned = (value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: ".", with: "")
        return cleaned.isEmpty ? fallback : cleaned
    }

    private func buildURL(base: String, action: String? = nil, credentials: XtreamCredentials) -> URL? {
        let cleanBase = normalizeURL(base)
        guard var components = URLComponents(string: "\(cleanBase)/player_api.php") else { return nil }
        var queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password)
        ]
        if let action = action { queryItems.append(URLQueryItem(name: "action", value: action)) }
        components.queryItems = queryItems
        return components.url
    }
    
    private func performRequest<T: Codable>(credentials: XtreamCredentials, action: String) async throws -> T {
        guard let url = buildURL(base: credentials.url, action: action, credentials: credentials) else {
            throw NetworkError.invalidURL("")
        }
        let request = buildIPTVRequest(url: url)
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw NetworkError.serverError("Hata")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func sanitizeURLString(_ urlString: String) -> String {
        var cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanURL.hasSuffix("/") { cleanURL = String(cleanURL.dropLast()) }
        if let range = cleanURL.range(of: "/player_api.php") {
            cleanURL = String(cleanURL[..<range.lowerBound])
        }
        if !cleanURL.lowercased().hasPrefix("http://") && !cleanURL.lowercased().hasPrefix("https://") {
            cleanURL = "http://" + cleanURL
        }
        return cleanURL
    }

    private func isKnownShortener(_ urlString: String) -> Bool {
        let shorteners = ["tinyurl.com", "bit.ly", "goo.gl", "t.co", "ow.ly", "is.gd"]
        let lower = urlString.lowercased()
        return shorteners.contains { lower.contains($0) }
    }

    private func cachedResolvedURL(forSanitizedURL urlString: String) -> String? {
        let cache = Self.storage.dictionary(forKey: Self.redirectCacheStorageKey) as? [String: String] ?? [:]
        return cache[urlString]
    }

    private func storeResolvedURL(_ resolvedURL: String, for originalURL: String) {
        let original = sanitizeURLString(originalURL)
        let resolved = sanitizeURLString(resolvedURL)
        guard original != resolved else { return }

        var cache = Self.storage.dictionary(forKey: Self.redirectCacheStorageKey) as? [String: String] ?? [:]
        cache[original] = resolved
        Self.storage.set(cache, forKey: Self.redirectCacheStorageKey)
    }
}
