import Foundation
import Combine

// MARK: - Content Type for Favorites
enum FavoriteContentType: String {
    case live = "favorites_live"
    case movie = "favorites_movie"
    case series = "favorites_series"
}

// MARK: - Favorites Manager
class FavoritesManager: ObservableObject {
    static let shared = FavoritesManager()
    
    // Separate sets for each content type
    @Published var liveFavorites: Set<String> = []
    @Published var movieFavorites: Set<String> = []
    @Published var seriesFavorites: Set<String> = []
    
    // Legacy combined set (for backward compatibility with count providers)
    var favorites: Set<String> {
        liveFavorites.union(movieFavorites).union(seriesFavorites)
    }
    
    init() {
        // Load each type separately
        if let data = UserDefaults.standard.array(forKey: FavoriteContentType.live.rawValue) as? [String] {
            liveFavorites = Set(data)
        }
        if let data = UserDefaults.standard.array(forKey: FavoriteContentType.movie.rawValue) as? [String] {
            movieFavorites = Set(data)
        }
        if let data = UserDefaults.standard.array(forKey: FavoriteContentType.series.rawValue) as? [String] {
            seriesFavorites = Set(data)
        }
        
        // Migrate old favorites if they exist and new ones are empty
        if liveFavorites.isEmpty && movieFavorites.isEmpty && seriesFavorites.isEmpty {
            if let oldData = UserDefaults.standard.array(forKey: "favorites") as? [String], !oldData.isEmpty {
                // Put all old favorites into live (most common use case)
                liveFavorites = Set(oldData)
                save(type: .live)
            }
        }
    }
    
    func toggle(_ id: String, type: FavoriteContentType = .live) {
        switch type {
        case .live:
            if liveFavorites.contains(id) { liveFavorites.remove(id) } else { liveFavorites.insert(id) }
        case .movie:
            if movieFavorites.contains(id) { movieFavorites.remove(id) } else { movieFavorites.insert(id) }
        case .series:
            if seriesFavorites.contains(id) { seriesFavorites.remove(id) } else { seriesFavorites.insert(id) }
        }
        save(type: type)
    }
    
    func isFavorite(_ id: String, type: FavoriteContentType = .live) -> Bool {
        switch type {
        case .live: return liveFavorites.contains(id)
        case .movie: return movieFavorites.contains(id)
        case .series: return seriesFavorites.contains(id)
        }
    }
    
    func favoritesCount(for type: FavoriteContentType) -> Int {
        switch type {
        case .live: return liveFavorites.count
        case .movie: return movieFavorites.count
        case .series: return seriesFavorites.count
        }
    }
    
    private func save(type: FavoriteContentType) {
        switch type {
        case .live:
            UserDefaults.standard.set(Array(liveFavorites), forKey: FavoriteContentType.live.rawValue)
        case .movie:
            UserDefaults.standard.set(Array(movieFavorites), forKey: FavoriteContentType.movie.rawValue)
        case .series:
            UserDefaults.standard.set(Array(seriesFavorites), forKey: FavoriteContentType.series.rawValue)
        }
    }
}
