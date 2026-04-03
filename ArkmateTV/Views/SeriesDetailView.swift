import SwiftUI

// MARK: - Series Detail View (Antigravity Edition)
struct SeriesDetailView: View {
    
    // MARK: - Parameters
    let seriesId: Int
    let seriesName: String
    let credentials: XtreamCredentials
    let onDismiss: () -> Void
    
    // MARK: - ViewModel
    @StateObject private var viewModel: SeriesDetailViewModel
    
    // MARK: - UI State
    @State private var selectedSeason: Int = 1
    @State private var selectedEpisode: XtreamEpisode?
    @State private var pendingEpisodeToPlay: XtreamEpisode?
    @State private var showResumePrompt = false
    @State private var showEpisodePlot: XtreamEpisode?
    @State private var expandedEpisodeId: String? = nil
    
    // Managers
    @ObservedObject private var favoritesManager = FavoritesManager.shared
    @ObservedObject private var progressManager = WatchProgressManager.shared
    @ObservedObject private var loc = LocalizationManager.shared
    
    // MARK: - Init
    init(seriesId: Int, seriesName: String, credentials: XtreamCredentials, onDismiss: @escaping () -> Void) {
        self.seriesId = seriesId
        self.seriesName = seriesName
        self.credentials = credentials
        self.onDismiss = onDismiss
        _viewModel = StateObject(wrappedValue: SeriesDetailViewModel(credentials: credentials, seriesId: seriesId))
    }
    
    // MARK: - Body
    var body: some View {
        GeometryReader { geo in
            let leadingSafe = geo.safeAreaInsets.leading
            let topSafe = geo.safeAreaInsets.top
            let bottomSafe = geo.safeAreaInsets.bottom
            let trailingSafe = geo.safeAreaInsets.trailing
            
            ZStack {
                // Background
                Color.black
                
                if viewModel.isLoading {
                    loadingView
                } else if let error = viewModel.errorMessage {
                    errorView(message: error)
                } else {
                    contentView(
                        leadingSafe: leadingSafe,
                        topSafe: topSafe,
                        bottomSafe: bottomSafe,
                        trailingSafe: trailingSafe
                    )
                }
            }
        }
        .ignoresSafeArea(.all, edges: .all)
        .fullScreenCover(item: $selectedEpisode) { episode in
            episodePlayer(episode: episode)
        }
        .confirmationDialog(
            loc.t("resume_or_start_over"),
            isPresented: $showResumePrompt,
            titleVisibility: .visible
        ) {
            Button(loc.t("resume")) {
                if let ep = pendingEpisodeToPlay {
                    selectedEpisode = ep
                }
            }
            Button(loc.t("start_over"), role: .destructive) {
                if let ep = pendingEpisodeToPlay {
                    progressManager.clearProgress(streamId: ep.id)
                    selectedEpisode = ep
                }
            }
            Button(loc.t("cancel"), role: .cancel) {
                pendingEpisodeToPlay = nil
            }
        } message: {
            Text(loc.t("resume_desc"))
        }
        .alert(item: $showEpisodePlot) { episode in
            Alert(
                title: Text(episode.title),
                message: Text(episode.plot ?? loc.t("summary_not_available")),
                dismissButton: .default(Text(loc.t("ok")))
            )
        }
        .task {
            debugLog("🎬 [VIEW] SeriesDetailView appeared for seriesId: \(seriesId)")
            await viewModel.loadData()
        }
        .onAppear {
            OrientationManager.shared.lockLandscape()
        }
        .onChange(of: viewModel.seasons) { _, newSeasons in
            if let first = newSeasons.first {
                selectedSeason = first
            }
        }
    }
    
    // MARK: - Loading View
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
                .tint(.blue)
            Text(loc.t("series_loading"))
                .foregroundColor(.gray)
        }
    }
    
    // MARK: - Error View
    private func errorView(message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 50))
                .foregroundColor(.orange)
            
            Text(message)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            HStack(spacing: 16) {
                Button(loc.t("retry")) {
                    Task { await viewModel.loadData() }
                }
                .buttonStyle(PrimaryButtonStyle())
                
                Button(loc.t("go_back"), action: onDismiss)
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
    
    // MARK: - Content View
    private func contentView(leadingSafe: CGFloat, topSafe: CGFloat, bottomSafe: CGFloat, trailingSafe: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            headerBar(leadingSafe: leadingSafe, topSafe: topSafe, trailingSafe: trailingSafe)
            
            // Main Content (Landscape Split)
            HStack(alignment: .top, spacing: 0) {
                // Left: Info Panel
                infoPanel(leadingSafe: leadingSafe)
                    .frame(width: 280 + leadingSafe)
                
                // Right: Seasons & Episodes
                VStack(alignment: .leading, spacing: 0) {
                    seasonTabs
                    episodesList(bottomSafe: bottomSafe, trailingSafe: trailingSafe)
                }
            }
        }
    }
    
    // MARK: - Header Bar
    private func headerBar(leadingSafe: CGFloat, topSafe: CGFloat, trailingSafe: CGFloat) -> some View {
        HStack {
            Button(action: onDismiss) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                    Text(loc.t("back"))
                }
                .foregroundColor(.white)
            }
            .padding(.leading, max(leadingSafe, 16) + 4)
            .padding(.vertical, 16)
            .padding(.top, max(topSafe, 0))
            
            HStack {
                Text(seriesName)
                    .font(.title2.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                
                Button(action: {
                    favoritesManager.toggle(String(seriesId), type: .series)
                }) {
                    Image(systemName: favoritesManager.isFavorite(String(seriesId), type: .series) ? "heart.fill" : "heart")
                        .foregroundColor(favoritesManager.isFavorite(String(seriesId), type: .series) ? .red : .gray)
                }
            }
            
            Spacer()
        }
        .padding(.trailing, max(trailingSafe, 16) + 4)
        .background(Color(white: 0.08))
    }
    
    // MARK: - Info Panel
    private func infoPanel(leadingSafe: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                // Poster
                if let cover = viewModel.info?.cover, let url = URL(string: cover) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable()
                                .aspectRatio(2/3, contentMode: .fill)
                                .cornerRadius(12)
                                .shadow(color: .black.opacity(0.5), radius: 10)
                        default:
                            posterPlaceholder
                        }
                    }
                    .frame(width: 180, height: 270)
                } else {
                    posterPlaceholder
                        .frame(width: 180, height: 270)
                }
                
                // Info Text
                VStack(alignment: .leading, spacing: 8) {
                    if let director = viewModel.info?.director {
                        infoRow(icon: "person.fill", label: loc.t("director"), value: director)
                    }
                    if let cast = viewModel.info?.cast {
                        infoRow(icon: "person.2.fill", label: loc.t("cast"), value: cast)
                    }
                    if let genre = viewModel.info?.genre {
                        infoRow(icon: "tag.fill", label: loc.t("genre"), value: genre)
                    }
                    if let rating = viewModel.info?.rating {
                        infoRow(icon: "star.fill", label: loc.t("rating"), value: rating)
                    }
                    
                    Divider().background(Color.gray.opacity(0.3))
                    
                    if let plot = viewModel.info?.plot, !plot.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(loc.t("summary"))
                                .font(.headline)
                                .foregroundColor(.blue)
                            Text(plot)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 8)
                    }
                    
                    if let cast = viewModel.info?.cast, !cast.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(loc.t("cast"))
                                .font(.headline)
                                .foregroundColor(.blue)
                            Text(cast)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                        }
                        .padding(.top, 8)
                    }
                    
                    if let director = viewModel.info?.director, !director.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(loc.t("director"))
                                .font(.headline)
                                .foregroundColor(.blue)
                            Text(director)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                        }
                        .padding(.top, 8)
                    }
                }
                .padding()
            }
            .padding(.top, 16)
            .padding(.leading, max(leadingSafe, 16))
            .padding(.trailing, 16)
        }
        .background(Color(white: 0.05))
    }
    
    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color.gray.opacity(0.2))
            .overlay(
                Image(systemName: "tv")
                    .font(.largeTitle)
                    .foregroundColor(.gray)
            )
    }
    
    private func infoRow(icon: String, label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(.blue)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.gray)
                Text(value)
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .lineLimit(2)
            }
        }
    }
    
    // MARK: - Season Tabs
    private var seasonTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(viewModel.seasons, id: \.self) { season in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedSeason = season
                        }
                    } label: {
                        Text("\(loc.t("season")) \(season)")
                            .font(.headline)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 20)
                            .background(
                                Capsule()
                                    .fill(selectedSeason == season ? Color.blue : Color.white.opacity(0.1))
                            )
                            .foregroundColor(.white)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .background(Color(white: 0.06))
        .padding(.top, 16)
    }
    
    // MARK: - Episodes List
    private func episodesList(bottomSafe: CGFloat, trailingSafe: CGFloat) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if let episodes = viewModel.episodesBySeason[selectedSeason] {
                    ForEach(episodes) { episode in
                        let progress = progressManager.getProgress(streamId: episode.id)
                        episodeRow(episode: episode, progress: progress)
                            .onLongPressGesture {
                                showEpisodePlot = episode
                            }
                            .contextMenu {
                                Button {
                                    selectedEpisode = episode
                                } label: {
                                    Label(loc.t("play"), systemImage: "play.fill")
                                }
                                if let plot = episode.plot, !plot.isEmpty {
                                    Button {
                                        showEpisodePlot = episode
                                    } label: {
                                        Label(loc.t("show_summary"), systemImage: "text.alignleft")
                                    }
                                }
                            }
                    }
                } else {
                    Text(loc.t("no_episodes_in_season"))
                        .foregroundColor(.gray)
                        .padding()
                }
            }
            .padding()
            .padding(.bottom, bottomSafe + 20)
            .padding(.trailing, max(trailingSafe, 16))
        }
        .background(Color(white: 0.03))
    }
    
    private func cleanEpisodeTitle(_ fullTitle: String) -> String {
        var cleaned = fullTitle
        if cleaned.lowercased().hasPrefix(seriesName.lowercased()) {
            cleaned = String(cleaned.dropFirst(seriesName.count))
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            if cleaned.hasPrefix("-") {
                cleaned = String(cleaned.dropFirst())
                cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            }
        }
        return cleaned
    }

    private func episodeRow(episode: XtreamEpisode, progress: WatchProgressManager.WatchProgress?) -> some View {
        let isExpanded = expandedEpisodeId == episode.id
        
        return VStack(spacing: 0) {
            Button {
                if let p = progress, p.currentTime > 60, p.currentTime < (p.duration - 60) {
                    pendingEpisodeToPlay = episode
                    showResumePrompt = true
                } else {
                    selectedEpisode = episode
                }
            } label: {
                HStack(spacing: 12) {
                    // Play Icon
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.2))
                            .frame(width: 44, height: 44)
                        Image(systemName: progress != nil ? "play.circle.fill" : "play.fill")
                            .foregroundColor(.blue)
                    }
                    
                    // Episode Info
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(loc.t("episode")) \(episode.episodeNum)")
                            .font(.caption)
                            .foregroundColor(.blue)
                        Text(cleanEpisodeTitle(episode.title))
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        
                        // Progress Bar if available
                        if let p = progress, p.duration > 0 {
                            VStack(alignment: .leading, spacing: 2) {
                                ProgressView(value: p.currentTime, total: p.duration)
                                    .tint(.blue)
                                Text("\(Int((p.currentTime / p.duration) * 100))% \(loc.t("watched"))")
                                    .font(.caption2)
                                    .foregroundColor(.gray)
                            }
                            .padding(.top, 4)
                            .frame(width: 150)
                        }
                    }
                    
                    Spacer()
                    
                    // Duration
                    if let duration = episode.duration {
                        Text(duration)
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                    
                    if let plot = episode.plot, !plot.isEmpty {
                        Button {
                            withAnimation {
                                if isExpanded {
                                    expandedEpisodeId = nil
                                } else {
                                    expandedEpisodeId = episode.id
                                }
                            }
                        } label: {
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .foregroundColor(.gray.opacity(0.8))
                                .padding(.horizontal, 8)
                        }
                        // This prevents the whole play button from catching the tap when the chevron is clicked
                        .buttonStyle(PlainButtonStyle())
                    } else {
                        Image(systemName: "chevron.right")
                            .foregroundColor(.gray.opacity(0.5))
                    }
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.05))
                )
            }
            .buttonStyle(PlainButtonStyle())
            
            // Expanded Plot Details
            if isExpanded, let plot = episode.plot, !plot.isEmpty {
                HStack {
                    Text(plot)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                        .lineSpacing(4)
                        .multilineTextAlignment(.leading)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.02))
                .cornerRadius(8)
                .padding(.top, 4)
            }
        }
    }
    
    // MARK: - Episode Player
    @ViewBuilder
    private func episodePlayer(episode: XtreamEpisode) -> some View {
        if let streamId = parseEpisodeStreamId(from: episode.id) {
            let tempStream = XtreamStream(
                streamId: streamId,
                seriesId: nil,
                name: "\(seriesName) - S\(episode.season)E\(episode.episodeNum)",
                streamType: "series",
                streamIcon: nil,
                cover: nil,
                plot: episode.plot,
                containerExtension: episode.containerExtension,
                categoryId: nil,
                epgChannelId: nil
            )
            
            if let url = NetworkManager.shared.buildStreamURL(stream: tempStream, credentials: credentials) {
                iOSVideoView(
                    url: url,
                    title: tempStream.name,
                    onDismiss: { selectedEpisode = nil },
                    streamId: streamId, // FIXED: Sending Episode's StreamID, not SeriesID
                    credentials: credentials,
                    streamType: .series,
                    plot: episode.plot
                )
                    .ignoresSafeArea()
            } else {
                Text(loc.t("url_build_failed")).foregroundColor(.red)
            }
        } else {
            Text(loc.t("invalid_episode_id")).foregroundColor(.red)
        }
    }

    private func parseEpisodeStreamId(from raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Int(trimmed), direct > 0 {
            return direct
        }
        if let asDouble = Double(trimmed), asDouble > 0 {
            return Int(asDouble)
        }
        return nil
    }
}

// MARK: - Button Styles
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(10)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.1))
            .foregroundColor(.white)
            .cornerRadius(10)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}
