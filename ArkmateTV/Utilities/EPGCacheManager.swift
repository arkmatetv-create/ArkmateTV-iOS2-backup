// MARK: - EPGCacheManager.swift
// Utilities/EPGCacheManager.swift
// iOS Version - Antigravity Edition

import Foundation
import Combine

@MainActor
class EPGCacheManager: ObservableObject {
    static let shared = EPGCacheManager()
    
    // Cache: streamId -> (current, next)
    @Published var cache: [Int: (EPGProgram?, EPGProgram?)] = [:]
    
    // NEW: Full daily list
    @Published var cacheFullList: [Int: [EPGProgram]] = [:]
    
    // Loading state to avoid duplicate requests
    private var loadingIds: Set<Int> = []
    
    private init() {}
    
    func getCurrentProgram(for streamId: Int) -> EPGProgram? {
        cache[streamId]?.0
    }
    
    func getNextProgram(for streamId: Int) -> EPGProgram? {
        cache[streamId]?.1
    }
    
    func getDailyPrograms(for streamId: Int) -> [EPGProgram] {
        cacheFullList[streamId] ?? []
    }
    
    func loadEPG(for streamId: Int, credentials: XtreamCredentials) {
        // Don't reload if already cached or loading
        if cache[streamId] != nil || loadingIds.contains(streamId) {
            return
        }
        
        loadingIds.insert(streamId)
        
        Task { @MainActor in
            do {
                let epgList = try await NetworkManager.shared.fetchEPG(credentials: credentials, streamId: streamId)
                
                if epgList.isEmpty {
                    print("⚠️ [EPG] Stream \(streamId): No EPG data from server")
                    self.cache[streamId] = (nil, nil)
                    self.loadingIds.remove(streamId)
                    return
                }
                
                let now = Date()
                let current = epgList.first { $0.start <= now && $0.end > now }
                let next = epgList.first { $0.start > now }
                
                self.cache[streamId] = (current, next)
                self.cacheFullList[streamId] = epgList
                self.loadingIds.remove(streamId)
                print("📺 [EPG] Loaded for stream \(streamId): \(current?.title ?? "N/A")")
            } catch {
                print("❌ [EPG] Error loading for stream \(streamId): \(error)")
                self.cache[streamId] = (nil, nil)
                self.loadingIds.remove(streamId)
            }
        }
    }
    
    func clearCache() {
        cache.removeAll()
        loadingIds.removeAll()
    }
}
