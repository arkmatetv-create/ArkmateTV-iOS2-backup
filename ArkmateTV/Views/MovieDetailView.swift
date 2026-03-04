// MARK: - MovieDetailView.swift
// iOS Film Detay Sayfası - Antigravity Edition
// Responsive Update: Better Phone Landscape Support + Watch Progress

import SwiftUI

struct MovieDetailView: View {
    let movie: XtreamStream
    let credentials: XtreamCredentials
    let onDismiss: () -> Void
    
    @State private var movieInfo: [String: Any]?
    @State private var isLoading = true
    @State private var showPlayer = false
    @State private var showResumePrompt = false
    
    // Favorites
    @ObservedObject private var favoritesManager = FavoritesManager.shared
    // Watch Progress
    @ObservedObject private var progressManager = WatchProgressManager.shared
    @ObservedObject private var loc = LocalizationManager.shared
    
    var body: some View {
        GeometryReader { geo in
            let leadingSafe = geo.safeAreaInsets.leading
            let trailingSafe = geo.safeAreaInsets.trailing
            let topSafe = geo.safeAreaInsets.top
            let bottomSafe = geo.safeAreaInsets.bottom
            
            ZStack(alignment: .topLeading) {
                // 1. Background Layer (Bulanık arka plan tam ekrana yayılsın)
                backgroundLayer
                
                // 2. Main Content
                if isLoading {
                    loadingView
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            // Header Space (safe area payı eklendi)
                            Color.clear.frame(height: max(topSafe, 20) + 50)
                            
                            if geo.size.width > 600 { // Landscape or iPad
                                landscapeContent(leadingSafe: leadingSafe, trailingSafe: trailingSafe)
                            } else { // Portrait
                                portraitContent
                            }
                        }
                        .padding(.bottom, bottomSafe + 40)
                    }
                }
                
                // 3. Floating Header (safe area payı eklendi)
                headerBar(leadingSafe: leadingSafe, topSafe: topSafe)
            }
        }
        .ignoresSafeArea(.all, edges: .all)
        .fullScreenCover(isPresented: $showPlayer) {
            if let url = NetworkManager.shared.buildStreamURL(stream: movie, credentials: credentials) {
                iOSVideoView(
                    url: url,
                    title: movieTitle,
                    onDismiss: { showPlayer = false },
                    streamId: movie.streamId, // Correctly using movie ID
                    credentials: credentials,
                    streamType: .movie,
                    plot: moviePlot
                )
                    .ignoresSafeArea()
            }
        }
        .confirmationDialog(
            loc.t("resume_or_start_over"),
            isPresented: $showResumePrompt,
            titleVisibility: .visible
        ) {
            Button(loc.t("resume")) {
                showPlayer = true
            }
            Button(loc.t("start_over"), role: .destructive) {
                if let id = movie.streamId {
                    progressManager.clearProgress(streamId: String(id))
                }
                showPlayer = true
            }
            Button(loc.t("cancel"), role: .cancel) {}
        } message: {
            Text(loc.t("resume_desc"))
        }
        .task {
            await loadMovieInfo()
        }
        .onAppear {
            OrientationManager.shared.lockLandscape()
        }
    }
    
    // MARK: - Background
    private var backgroundLayer: some View {
        GeometryReader { proxy in
            if let cover = movie.cover ?? movie.streamIcon, let url = URL(string: cover) {
                AsyncImage(url: url) { image in
                    image.resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height + 100)
                        .blur(radius: 40)
                        .overlay(Color.black.opacity(0.8))
                } placeholder: {
                    Color.black
                }
            } else {
                Color.black
            }
        }
        .ignoresSafeArea()
    }
    
    private var loadingView: some View {
        VStack {
            ProgressView()
                .scaleEffect(1.5)
                .tint(.white)
            Text(loc.t("movie_loading"))
                .foregroundColor(.white.opacity(0.7))
                .padding(.top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    // MARK: - Layouts
    
    // Landscape Layout (iPhone Landscape & iPad)
    private func landscapeContent(leadingSafe: CGFloat, trailingSafe: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 30) {
            // Left: Poster & Action
            VStack(spacing: 16) {
                posterView
                    .frame(width: 200) // Fixed sensible width
                
                playButton
                    .frame(width: 200)
            }
            .padding(.leading, max(leadingSafe, 20) + 20) // Left padding (Notch side)
            
            // Right: Info
            VStack(alignment: .leading, spacing: 12) {
                infoContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, max(trailingSafe, 20) + 20)
        }
        .padding(.top, 20)
    }
    
    // Portrait Layout
    private var portraitContent: some View {
        VStack(spacing: 24) {
            // Poster
            posterView
                .frame(width: 180)
            
            // Play Button
            playButton
                .padding(.horizontal, 40)
            
            // Info
            VStack(alignment: .leading, spacing: 16) {
                infoContent
            }
            .padding(.horizontal, 24)
        }
        .padding(.top, 20)
    }
    
    // MARK: - Components
    
    private var infoContent: some View {
        Group {
            // Title
            HStack {
                Text(movieTitle)
                    .font(.system(size: 28, weight: .bold)) // Slightly smaller title
                    .foregroundColor(.white)
                
                Button(action: {
                    if let id = movie.streamId {
                        favoritesManager.toggle(String(id), type: .movie)
                    }
                }) {
                    if let id = movie.streamId {
                        Image(systemName: favoritesManager.isFavorite(String(id), type: .movie) ? "heart.fill" : "heart")
                            .font(.title2)
                            .foregroundColor(favoritesManager.isFavorite(String(id), type: .movie) ? .red : .gray)
                            .padding(8)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Circle())
                    }
                }
            }
            
            // Stats
            HStack(spacing: 12) {
                if let rating = movieRating {
                    badge(icon: "star.fill", text: rating, color: .yellow)
                }
                if let year = releaseYear {
                    badge(text: year)
                }
                if let duration = movieDuration {
                    badge(text: duration)
                }
            }
            
            // Progress Bar (if watched)
            if let id = movie.streamId, 
               let progress = progressManager.getProgress(streamId: String(id)), 
               progress.duration > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress.currentTime, total: progress.duration)
                        .tint(.blue)
                    Text("\(Int((progress.currentTime / progress.duration) * 100))% \(loc.t("watched")) • \(formatTime(progress.currentTime)) / \(formatTime(progress.duration))")
                        .font(.caption)
                        .foregroundColor(.blue)
                }
                .padding(.top, 4)
            }
            
            // Genre
            if let genre = movieInfo?["genre"] as? String, !genre.isEmpty {
                Text(genre)
                    .font(.subheadline)
                    .foregroundColor(.blue)
                    .padding(.top, 2)
            }
            
            Divider().background(Color.white.opacity(0.2)).padding(.vertical, 8)
            
            // Plot
            if let plot = moviePlot, !plot.isEmpty {
                Text(plot)
                    .font(.body)
                    .foregroundColor(.white.opacity(0.9))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            // Cast
            VStack(alignment: .leading, spacing: 12) {
                if let director = movieInfo?["director"] as? String, !director.isEmpty {
                    detailRow(title: loc.t("director"), value: director)
                }
                if let cast = movieInfo?["cast"] as? String, !cast.isEmpty {
                    detailRow(title: loc.t("cast"), value: cast)
                }
            }
            .padding(.top, 8)
        }
    }
    
    private var posterView: some View {
        AsyncImage(url: URL(string: movie.cover ?? movie.streamIcon ?? "")) { phase in
            if let image = phase.image {
                image.resizable()
                    .aspectRatio(2/3, contentMode: .fit)
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.1))
                    .aspectRatio(2/3, contentMode: .fit)
                    .overlay(Image(systemName: "film").font(.largeTitle).foregroundColor(.gray))
            }
        }
    }
    
    private var isResumed: Bool {
        if let id = movie.streamId, 
           let progress = progressManager.getProgress(streamId: String(id)),
           progress.currentTime > 60, // en az 1 dk izlenmiş olmalı
           progress.currentTime < (progress.duration - 60) { // bitmeye yakın olmamalı
            return true
        }
        return false
    }
    
    private var playButton: some View {
        Button(action: {
            if isResumed {
                showResumePrompt = true
            } else {
                showPlayer = true
            }
        }) {
            HStack {
                Image(systemName: isResumed ? "play.circle.fill" : "play.fill")
                Text(isResumed ? loc.t("resume") : loc.t("play"))
                    .fontWeight(.bold)
            }
            .foregroundColor(.white)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color(red: 0.18, green: 0.75, blue: 0.40)) // Apple-like bright green
            .cornerRadius(10)
        }
    }
    
    private func headerBar(leadingSafe: CGFloat, topSafe: CGFloat) -> some View {
        HStack {
            Button(action: onDismiss) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                    Text(loc.t("back"))
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.4))
                .cornerRadius(20)
            }
            Spacer()
        }
        .padding(.leading, max(leadingSafe, 16) + 4) // Safe padding
        .padding(.top, max(topSafe, 10))
    }
    
    // MARK: - Helpers
    private func badge(icon: String? = nil, text: String, color: Color = .white) -> some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon).foregroundColor(color)
            }
            Text(text).fontWeight(.medium).foregroundColor(.white)
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.15))
        .cornerRadius(6)
    }
    
    private func detailRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.gray)
            Text(value)
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.9))
        }
    }
    
    private func formatTime(_ seconds: Double) -> String {
        let s = Int(seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        if h > 0 { return String(format: "%dh %02dm", h, m) }
        return String(format: "%02dm", m)
    }
    
    // MARK: - Computed Properties
    private var movieTitle: String { (movieInfo?["name"] as? String) ?? movie.name }
    private var moviePlot: String? { (movieInfo?["plot"] as? String) ?? movie.plot }
    
    private var releaseYear: String? {
        if let date = movieInfo?["releasedate"] as? String, date.count >= 4 { return String(date.prefix(4)) }
        return nil
    }
    
    private var movieDuration: String? {
        if let duration = movieInfo?["duration"] as? String, !duration.isEmpty { return duration }
        if let secs = movieInfo?["duration_secs"] as? Int { return "\(secs / 60) \(loc.t("minutes_short"))" }
        return nil
    }
    
    private var movieRating: String? {
        if let rating = movieInfo?["rating"] as? String, !rating.isEmpty { return rating }
        if let r = movieInfo?["rating"] as? Double { return String(format: "%.1f", r) }
        return nil
    }
    
    private func loadMovieInfo() async {
        isLoading = true
        do {
            if let data = try await NetworkManager.shared.fetchMovieInfo(credentials: credentials, vodId: movie.id),
               let info = data["info"] as? [String: Any] {
                await MainActor.run { self.movieInfo = info }
            }
        } catch { }
        isLoading = false
    }
}
