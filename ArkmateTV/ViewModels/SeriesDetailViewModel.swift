import Foundation
import Combine

// MARK: - Series Detail ViewModel (Antigravity Edition)
@MainActor
class SeriesDetailViewModel: ObservableObject {
    
    // MARK: - Published Properties (UI Bindings)
    @Published var seasons: [Int] = []
    @Published var episodesBySeason: [Int: [XtreamEpisode]] = [:]
    @Published var info: XtreamSeriesInfo?
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    // MARK: - Dependencies
    private let credentials: XtreamCredentials
    private let seriesId: Int
    
    // MARK: - Init
    init(credentials: XtreamCredentials, seriesId: Int) {
        self.credentials = credentials
        self.seriesId = seriesId
    }
    
    // MARK: - Load Data
    func loadData() async {
        guard !isLoading else { return } // Prevent double-loading
        
        isLoading = true
        errorMessage = nil
        
        print("🎬 [VM] Loading series: \(seriesId)")
        
        do {
            let result = try await NetworkManager.shared.fetchSeriesDetails(
                credentials: credentials,
                seriesId: seriesId
            )
            
            // Update UI on Main Actor (already @MainActor class)
            self.info = result.info
            self.episodesBySeason = result.episodes
            self.seasons = result.episodes.keys.sorted()
            
            if self.seasons.isEmpty {
                self.errorMessage = "Bu dizi için bölüm bulunamadı."
                print("⚠️ [VM] No seasons found")
            } else {
                print("🟢 [VM] Loaded \(self.seasons.count) seasons")
            }
            
        } catch {
            self.errorMessage = "Yüklenemedi: \(error.localizedDescription)"
            print("❌ [VM] Error: \(error)")
        }
        
        isLoading = false
    }
}
