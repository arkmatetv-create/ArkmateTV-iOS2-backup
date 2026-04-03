import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private func dismissLandscapeKeyboard() {
    #if canImport(UIKit)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
}

private func normalizedLandscapeSearchValue(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }

    let replacements: [String: String] = [
        "ı": "i", "İ": "i",
        "ş": "s", "Ş": "s",
        "ğ": "g", "Ğ": "g",
        "ü": "u", "Ü": "u",
        "ö": "o", "Ö": "o",
        "ç": "c", "Ç": "c"
    ]

    let normalized = replacements.reduce(into: trimmed.lowercased(with: Locale(identifier: "tr_TR"))) { partial, replacement in
        partial = partial.replacingOccurrences(of: replacement.key.lowercased(with: Locale(identifier: "tr_TR")), with: replacement.value)
    }

    return normalized.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "tr_TR"))
}

private func landscapeSearchMatches(_ source: String, query: String) -> Bool {
    let normalizedQuery = normalizedLandscapeSearchValue(query)
    guard !normalizedQuery.isEmpty else { return true }
    return normalizedLandscapeSearchValue(source).contains(normalizedQuery)
}

// MARK: - Live Stream List View (Grid + Player Controls Menu)
struct LiveStreamListView: View {
    private enum LiveChannelLayout: String {
        case grid
        case list
    }

    let credentials: XtreamCredentials
    let category: XtreamCategory?
    let allCategories: [XtreamCategory]
    let onGoHome: (() -> Void)?
    let onSwitchPlaylist: (() -> Void)?

    init(
        credentials: XtreamCredentials,
        category: XtreamCategory?,
        allCategories: [XtreamCategory],
        onGoHome: (() -> Void)? = nil,
        onSwitchPlaylist: (() -> Void)? = nil
    ) {
        self.credentials = credentials
        self.category = category
        self.allCategories = allCategories
        self.onGoHome = onGoHome
        self.onSwitchPlaylist = onSwitchPlaylist
    }

    @State private var streams: [XtreamStream] = []
    @State private var allLiveStreams: [XtreamStream] = []
    @State private var isLoading = false
    @State private var searchText = ""
    @State private var selectedStream: XtreamStream?
    @State private var showSearch = true
    @State private var showOptionsMenu = false
    @State private var statusText: String?
    @State private var sortAscending = true
    @FocusState private var isSearchFocused: Bool

    @AppStorage("liveHideChannelNames") private var hideChannelNames = false
    @AppStorage("liveChannelLayout") private var liveChannelLayoutStorage = LiveChannelLayout.grid.rawValue

    @ObservedObject private var loc = LocalizationManager.shared
    @ObservedObject private var epgCache = EPGCacheManager.shared
    @ObservedObject private var favoritesManager = FavoritesManager.shared

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 5)
    private let accentBlue = Color(red: 0.20, green: 0.50, blue: 1.00)
    private var loadTaskKey: String {
        "\(credentials.url)|\(credentials.username)|\(category?.id ?? "none")"
    }
    private var liveChannelLayout: LiveChannelLayout {
        LiveChannelLayout(rawValue: liveChannelLayoutStorage) ?? .grid
    }

    enum SpecialCategory: String {
        case favorites = "-1"
        case history = "-2"
        case all = "0"
    }

    var filteredStreams: [XtreamStream] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return streams }

        let sourceStreams = allLiveStreams.isEmpty ? streams : allLiveStreams
        var seenIDs = Set<Int>()

        return sourceStreams
            .filter { stream in
                streamMatchesSearch(stream, query: trimmedQuery)
            }
            .filter { stream in
                let stableID = stream.streamId ?? stream.seriesId ?? Int(stream.id)
                return seenIDs.insert(stableID).inserted
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var activePlaylist: [XtreamStream] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedQuery.isEmpty ? streams : filteredStreams
    }

    private var indexedFilteredStreams: [(offset: Int, element: XtreamStream)] {
        Array(filteredStreams.enumerated())
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { dismissSearchFocus() }

            if category == nil {
                VStack(spacing: 20) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 150)
                        .opacity(0.5)

                    Text(loc.t("please_select_category"))
                        .font(.title3)
                        .foregroundColor(.gray)
                }
            } else if isLoading {
                ProgressView(loc.t("loading"))
                    .foregroundColor(.white)
            } else if streams.isEmpty {
                VStack {
                    Image(systemName: "tv.slash")
                        .font(.largeTitle)
                        .foregroundColor(.gray)
                    Text(loc.t("no_channels_found"))
                        .foregroundColor(.gray)
                        .padding()
                }
            } else {
                VStack(spacing: 10) {
                    headerBar

                    if showSearch {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.gray)
                            TextField(loc.t("search"), text: $searchText)
                                .textFieldStyle(.plain)
                                .foregroundColor(.white)
                                .focused($isSearchFocused)
                                .submitLabel(.search)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .onSubmit { dismissSearchFocus() }

                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                    isSearchFocused = true
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.gray)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(10)
                        .padding(.horizontal, 14)
                    }

                    ScrollView {
                        if liveChannelLayout == .grid {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(indexedFilteredStreams, id: \.offset) { item in
                                    let stream = item.element
                                    streamCard(stream)
                                        .onAppear {
                                            if let id = stream.streamId {
                                                epgCache.loadEPG(for: id, credentials: credentials)
                                            }
                                        }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 16)
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(indexedFilteredStreams, id: \.offset) { item in
                                    let stream = item.element
                                    streamListRow(stream)
                                        .onAppear {
                                            if let id = stream.streamId {
                                                epgCache.loadEPG(for: id, credentials: credentials)
                                            }
                                        }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 16)
                        }
                    }
                    .scrollDismissesKeyboard(.immediately)
                }
            }

            if showOptionsMenu {
                optionsOverlay
            }

            if let statusText {
                VStack {
                    Spacer()
                    Text(statusText)
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.7))
                        .cornerRadius(12)
                        .padding(.bottom, 28)
                }
                .transition(.opacity)
            }
        }
        .fullScreenCover(item: $selectedStream) { stream in
            if let url = NetworkManager.shared.buildStreamURL(stream: stream, credentials: credentials) {
                iOSVideoView(
                    url: url,
                    title: stream.name,
                    onDismiss: {
                        selectedStream = nil
                        if category?.id == "__history__" || category?.id == "__favorites__" {
                            Task { await loadData() }
                        }
                    },
                    streamId: stream.streamId,
                    credentials: credentials,
                    playlist: activePlaylist,
                    streamType: .live,
                    categories: allCategories,
                    allStreams: allLiveStreams
                )
                .ignoresSafeArea()
            }
        }
        .task(id: loadTaskKey) {
            if category != nil {
                await loadData()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            Text(category?.name ?? loc.t("channels"))
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)
                .lineLimit(1)

            Spacer()

            layoutToggle

            Button(action: {
                withAnimation { showSearch.toggle() }
                if !showSearch {
                    dismissSearchFocus()
                }
            }) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)

            Button(action: {
                dismissSearchFocus()
                withAnimation { showOptionsMenu = true }
            }) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var layoutToggle: some View {
        HStack(spacing: 4) {
            layoutToggleButton(layout: .grid, icon: "square.grid.2x2.fill", label: loc.t("grid_view"))
            layoutToggleButton(layout: .list, icon: "list.bullet", label: loc.t("list_view"))
        }
        .padding(4)
        .background(Color.white.opacity(0.08))
        .clipShape(Capsule())
    }

    private func layoutToggleButton(layout: LiveChannelLayout, icon: String, label: String) -> some View {
        let isSelected = liveChannelLayout == layout

        return Button(action: {
            setChannelLayout(layout)
        }) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(isSelected ? .white : .gray)
                .frame(width: 38, height: 30)
                .background(isSelected ? accentBlue : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func streamCard(_ stream: XtreamStream) -> some View {
        Button(action: {
            dismissSearchFocus()
            selectedStream = stream
        }) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(white: 0.08))

                VStack(spacing: 0) {
                    StreamThumbnail(url: stream.streamIcon, size: 90)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, 10)

                    if !hideChannelNames {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stream.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            if let id = stream.streamId, let program = epgCache.getCurrentProgram(for: id) {
                                Text(program.title)
                                    .font(.system(size: 10))
                                    .foregroundColor(accentBlue)
                                    .lineLimit(1)
                            } else {
                                Text(loc.t("live_broadcast"))
                                    .font(.system(size: 10))
                                    .foregroundColor(.gray)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    } else {
                        Spacer().frame(height: 10)
                    }
                }

                VStack {
                    HStack {
                        Spacer()
                        Button(action: { toggleFavorite(stream: stream) }) {
                            Image(systemName: isFavorite(stream) ? "heart.fill" : "heart")
                                .font(.system(size: 14))
                                .foregroundColor(isFavorite(stream) ? .red : .white.opacity(0.8))
                                .padding(7)
                                .background(Color.black.opacity(0.45))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(8)
            }
            .frame(height: 168)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func streamListRow(_ stream: XtreamStream) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: {
                dismissSearchFocus()
                selectedStream = stream
            }) {
                HStack(spacing: 14) {
                    StreamThumbnail(url: stream.streamIcon, size: 64)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(stream.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        if let id = stream.streamId, let program = epgCache.getCurrentProgram(for: id) {
                            Text(program.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(accentBlue)
                                .lineLimit(1)
                        } else {
                            Text(loc.t("live_broadcast"))
                                .font(.system(size: 13))
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        }

                        if let id = stream.streamId, let nextProgram = epgCache.getNextProgram(for: id) {
                            Text(nextProgram.title)
                                .font(.system(size: 11))
                                .foregroundColor(.gray.opacity(0.85))
                                .lineLimit(1)
                        } else {
                            Text(category?.name ?? loc.t("channel_list"))
                                .font(.system(size: 11))
                                .foregroundColor(.gray.opacity(0.75))
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 8) {
                        Text(loc.t("live_badge"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(accentBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(accentBlue.opacity(0.14))
                            .clipShape(Capsule())

                        if let id = stream.streamId, let currentProgram = epgCache.getCurrentProgram(for: id) {
                            Text(currentProgram.timeRange)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.gray.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 30)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                .background(Color(white: 0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            Button(action: { toggleFavorite(stream: stream) }) {
                Image(systemName: isFavorite(stream) ? "heart.fill" : "heart")
                    .font(.system(size: 14))
                    .foregroundColor(isFavorite(stream) ? .red : .white.opacity(0.8))
                    .padding(7)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(10)
        }
    }

    private var optionsOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { withAnimation { showOptionsMenu = false } }

            VStack(spacing: 12) {
                optionButton(liveChannelLayout == .grid ? loc.t("list_view") : loc.t("grid_view")) {
                    setChannelLayout(liveChannelLayout == .grid ? .list : .grid)
                    withAnimation { showOptionsMenu = false }
                }

                if liveChannelLayout == .grid {
                    optionButton(hideChannelNames ? loc.t("show_channel_names") : loc.t("hide_channel_names")) {
                        hideChannelNames.toggle()
                        withAnimation { showOptionsMenu = false }
                        showTransientStatus(hideChannelNames ? loc.t("channel_names_hidden") : loc.t("channel_names_visible"))
                    }
                }

                optionButton(loc.t("sorting")) {
                    sortAscending.toggle()
                    sortStreams()
                    withAnimation { showOptionsMenu = false }
                }

                optionButton(loc.t("update_playlist_content")) {
                    Task { await loadData() }
                    withAnimation { showOptionsMenu = false }
                    showTransientStatus(loc.t("playlist_updated"))
                }

                optionButton(loc.t("go_home")) {
                    withAnimation { showOptionsMenu = false }
                    onGoHome?()
                }

                optionButton(loc.t("switch_playlist"), textColor: .red) {
                    withAnimation { showOptionsMenu = false }
                    if let onSwitchPlaylist {
                        onSwitchPlaylist()
                    } else {
                        showTransientStatus(loc.t("playlist_switch_unavailable"))
                    }
                }

                optionButton(loc.t("cancel")) {
                    withAnimation { showOptionsMenu = false }
                }
            }
            .padding(18)
            .frame(maxWidth: 520)
            .background(Color(white: 0.93))
            .cornerRadius(26)
            .padding(.horizontal, 26)
        }
    }

    private func optionButton(_ title: String, textColor: Color = .black, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.gray.opacity(0.25))
                .cornerRadius(18)
        }
        .buttonStyle(.plain)
    }

    private func showTransientStatus(_ message: String) {
        withAnimation { statusText = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation { statusText = nil }
        }
    }

    private func dismissSearchFocus() {
        guard isSearchFocused else { return }
        isSearchFocused = false
        dismissLandscapeKeyboard()
    }

    private func setChannelLayout(_ layout: LiveChannelLayout) {
        guard liveChannelLayout != layout else { return }
        liveChannelLayoutStorage = layout.rawValue
        showTransientStatus(layout == .grid ? loc.t("grid_view_enabled") : loc.t("list_view_enabled"))
    }

    private func streamMatchesSearch(_ stream: XtreamStream, query: String) -> Bool {
        if landscapeSearchMatches(stream.name, query: query) {
            return true
        }

        let matchedCategoryNames = stream.categoryId?
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap { categoryID in
                allCategories.first(where: { $0.id == categoryID })?.name
            } ?? []

        return matchedCategoryNames.contains(where: { landscapeSearchMatches($0, query: query) })
    }

    private func loadData() async {
        isLoading = true
        streams = []
        allLiveStreams = []
        searchText = ""
        isSearchFocused = false

        do {
            let allStreams = try await NetworkManager.shared.fetchLiveStreams(credentials: credentials)
            allLiveStreams = allStreams

            if let catId = category?.id {
                switch catId {
                case "__favorites__":
                    streams = allStreams.filter { isFavorite($0) }
                case "__history__":
                    let historyIds = HistoryManager.shared.getLiveHistory()
                    streams = historyIds.compactMap { histId in
                        allStreams.first { $0.streamId == histId }
                    }
                case SpecialCategory.all.rawValue:
                    streams = allStreams
                default:
                    streams = allStreams.filter { matchesCategory($0.categoryId, targetCategoryId: catId) }
                }
            }

            if category?.id != "__history__" {
                sortStreams()
            }

        } catch {
            debugLog("Error loading live: \(error)")
        }

        isLoading = false
    }

    private func sortStreams() {
        if sortAscending {
            streams.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } else {
            streams.sort { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        }
    }

    private func isFavorite(_ stream: XtreamStream) -> Bool {
        guard let id = stream.streamId else { return false }
        return favoritesManager.isFavorite(String(id), type: .live)
    }

    private func toggleFavorite(stream: XtreamStream) {
        guard let id = stream.streamId else { return }
        favoritesManager.toggle(String(id), type: .live)
    }

    private func matchesCategory(_ streamCategory: String?, targetCategoryId: String) -> Bool {
        guard let streamCategory else { return false }
        let normalizedTarget = targetCategoryId.trimmingCharacters(in: .whitespacesAndNewlines)
        return streamCategory
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .contains(normalizedTarget)
    }
}

// MARK: - VOD Stream Grid View (Movies & Series)
struct VodStreamGridView: View {
    let credentials: XtreamCredentials
    let category: XtreamCategory?
    let type: StreamType
    
    enum StreamType { case movie, series }
    enum SortOption: CaseIterable {
        case alphaAsc
        case alphaDesc
        case favorites
        case newest

        func title(loc: LocalizationManager) -> String {
            switch self {
            case .alphaAsc:
                return loc.t("sort_a_to_z")
            case .alphaDesc:
                return loc.t("sort_z_to_a")
            case .favorites:
                return loc.t("favorites")
            case .newest:
                return loc.t("newly_added")
            }
        }
    }
    
    @State private var streams: [XtreamStream] = []
    @State private var allStreams: [XtreamStream] = []
    @State private var isLoading = false
    @State private var searchText = ""
    @State private var sortOption: SortOption = .alphaAsc
    @FocusState private var isSearchFocused: Bool
    
    // Navigation States
    @State private var selectedStream: XtreamStream? // For Movies
    @State private var selectedSeries: XtreamStream? // For Series Detail
    
    @ObservedObject private var loc = LocalizationManager.shared
    @ObservedObject private var favoritesManager = FavoritesManager.shared
    
    let columns = [GridItem(.adaptive(minimum: 120), spacing: 16)]
    private var loadTaskKey: String {
        let typeKey = type == .movie ? "movie" : "series"
        return "\(typeKey)|\(credentials.url)|\(credentials.username)|\(category?.id ?? "none")"
    }
    
    var filteredStreams: [XtreamStream] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = trimmedQuery.isEmpty ? streams : (allStreams.isEmpty ? streams : allStreams)
        
        // Search filter
        if !trimmedQuery.isEmpty {
            result = result.filter { landscapeSearchMatches($0.name, query: trimmedQuery) }
        }
        
        // Sorting
        switch sortOption {
        case .alphaAsc:
            result = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .alphaDesc:
            result = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        case .favorites:
            result = result.filter { isFavorite($0) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newest:
            // Use ID as proxy for "newest" (higher ID = newer)
            result = result.sorted { ($0.streamId ?? $0.seriesId ?? 0) > ($1.streamId ?? $1.seriesId ?? 0) }
        }
        
        return result
    }
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.9)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { dismissSearchFocus() }
            
            if category == nil {
                VStack(spacing: 20) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 150)
                        .opacity(0.5)
                    
                    Text(loc.t("please_select_category"))
                        .font(.title3)
                        .foregroundColor(.gray)
                }
            } else if isLoading {
                ProgressView(loc.t("connecting"))
                    .foregroundColor(.white)
            } else if streams.isEmpty {
                Text(loc.t("no_content_found"))
                    .foregroundColor(.gray)
            } else {
                VStack(spacing: 0) {
                    // Sort Bar with Search
                    HStack(spacing: 12) {
                        Text("\(filteredStreams.count) \(loc.t("content"))")
                            .font(.caption)
                            .foregroundColor(.gray)
                        
                        Spacer()
                        
                        // Search Field
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.gray)
                                .font(.caption)
                            
                            TextField(loc.t("search"), text: $searchText)
                                .textFieldStyle(.plain)
                                .foregroundColor(.white)
                                .font(.caption)
                                .frame(width: 120)
                                .focused($isSearchFocused)
                                .submitLabel(.search)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .onSubmit { dismissSearchFocus() }
                            
                            if !searchText.isEmpty {
                                Button(action: { searchText = "" }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.gray)
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(8)
                        
                        // Sort Picker
                        Picker(loc.t("sort"), selection: $sortOption) {
                            ForEach(SortOption.allCases, id: \.self) { option in
                                Text(option.title(loc: loc)).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        .accentColor(.blue)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color(white: 0.1))
                    
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(filteredStreams) { stream in
                                ZStack(alignment: .topTrailing) {
                                    Button(action: {
                                        dismissSearchFocus()
                                        if type == .movie {
                                            selectedStream = stream
                                        } else {
                                            selectedSeries = stream
                                        }
                                    }) {
                                        VStack {
                                            AsyncImage(url: URL(string: stream.posterImage ?? "")) { image in
                                                image.resizable().aspectRatio(2/3, contentMode: .fill)
                                            } placeholder: {
                                                Rectangle().fill(Color.gray.opacity(0.3))
                                                    .aspectRatio(2/3, contentMode: .fit)
                                                    .overlay(Image(systemName: type == .movie ? "film" : "tv").foregroundColor(.gray))
                                            }
                                            .cornerRadius(8)
                                            .shadow(radius: 4)

                                            Text(stream.name)
                                                .font(.caption)
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                                .multilineTextAlignment(.center)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button(action: {
                                        toggleFavorite(stream: stream)
                                    }) {
                                        Image(systemName: isFavorite(stream) ? "heart.fill" : "heart")
                                            .font(.system(size: 18))
                                            .foregroundColor(isFavorite(stream) ? .red : .white.opacity(0.8))
                                            .padding(6)
                                            .background(Color.black.opacity(0.6))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(6)
                                }
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .simultaneousGesture(
                        TapGesture().onEnded { dismissSearchFocus() }
                    )
                }
            }
        }
        // Detail Sheet (Movies) - Show details, not play directly
        .fullScreenCover(item: $selectedStream) { movie in
            MovieDetailView(
                movie: movie,
                credentials: credentials,
                onDismiss: { 
                    selectedStream = nil
                    if category?.id == "__history__" || category?.id == "__favorites__" {
                        Task { await loadData() }
                    }
                }
            )
        }
        // Detail Sheet (Series)
        .fullScreenCover(item: $selectedSeries) { series in
            // Series kullanır seriesId, streamId değil!
            // XtreamStream.id computed property: streamId ?? seriesId ?? 0
            let actualId = series.seriesId ?? series.streamId ?? 0
            if actualId > 0 {
                SeriesDetailView(
                    seriesId: actualId,
                    seriesName: series.name,
                    credentials: credentials,
                    onDismiss: { 
                        selectedSeries = nil
                        if category?.id == "__history__" || category?.id == "__favorites__" {
                            Task { await loadData() }
                        }
                    }
                )
            } else {
                Text(loc.t("invalid_series_id"))
                    .onAppear { debugLog("❌ Series has no valid ID: streamId=\(String(describing: series.streamId)), seriesId=\(String(describing: series.seriesId))") }
            }
        }
        .task(id: loadTaskKey) {
            if category != nil {
                await loadData()
            }
        }
    }
    
    private func loadData() async {
        isLoading = true
        streams = []
        allStreams = []
        searchText = "" // Clear search when category changes
        isSearchFocused = false
        
        do {
            let all: [XtreamStream]
            if type == .movie {
                all = try await NetworkManager.shared.fetchVodStreams(credentials: credentials)
            } else {
                all = try await NetworkManager.shared.fetchSeries(credentials: credentials)
            }
            allStreams = all
            
            // Handle special categories
            guard let catId = category?.id else {
                streams = all
                isLoading = false
                return
            }
            
            switch catId {
            case "__favorites__":
                streams = all.filter { isFavorite($0) }
            case "__newest__":
                // Sort by ID descending (higher ID = newer), take first 100
                streams = Array(all.sorted { ($0.streamId ?? $0.seriesId ?? 0) > ($1.streamId ?? $1.seriesId ?? 0) }.prefix(100))
            case "__history__":
                // Get history IDs and filter
                let historyIds: [Int]
                if type == .movie {
                    historyIds = HistoryManager.shared.getMovieHistory()
                } else {
                    historyIds = HistoryManager.shared.getSeriesHistory()
                }
                // Filter and maintain order
                streams = historyIds.compactMap { histId in
                    all.first { ($0.streamId ?? $0.seriesId ?? 0) == histId }
                }
            default:
                streams = all.filter { matchesCategory($0.categoryId, targetCategoryId: catId) }
            }
            
        } catch {
            debugLog("❌ Error loading VOD: \(error)")
        }
        isLoading = false
    }

    private func dismissSearchFocus() {
        guard isSearchFocused else { return }
        isSearchFocused = false
        dismissLandscapeKeyboard()
    }
    
    // MARK: - Favorites
    private func isFavorite(_ stream: XtreamStream) -> Bool {
        let id = type == .movie ? stream.streamId : stream.seriesId
        guard let id = id else { return false }
        let favType: FavoriteContentType = type == .movie ? .movie : .series
        return favoritesManager.isFavorite(String(id), type: favType)
    }
    
    private func toggleFavorite(stream: XtreamStream) {
        let id = type == .movie ? stream.streamId : stream.seriesId
        guard let id = id else { return }
        let favType: FavoriteContentType = type == .movie ? .movie : .series
        favoritesManager.toggle(String(id), type: favType)
    }

    private func matchesCategory(_ streamCategory: String?, targetCategoryId: String) -> Bool {
        guard let streamCategory else { return false }
        let normalizedTarget = targetCategoryId.trimmingCharacters(in: .whitespacesAndNewlines)
        return streamCategory
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .contains(normalizedTarget)
    }
}

// MARK: - Settings View
struct SettingsView: View {
    let onSwitchPlaylist: () -> Void
    let onLogout: () -> Void
    @ObservedObject private var loc = LocalizationManager.shared
    @AppStorage("bufferSize") private var bufferSize: Int = 3000
    
    // Sorted languages for picker
    private var sortedLanguages: [(String, String)] {
        [
            ("tr", "🇹🇷 Türkçe"),
            ("en", "🇬🇧 English"),
            ("de", "🇩🇪 Deutsch"),
            ("fr", "🇫🇷 Français"),
            ("es", "🇪🇸 Español"),
            ("ar", "🇸🇦 العربية"),
            ("it", "🇮🇹 Italiano"),
            ("pt", "🇵🇹 Português"),
            ("ru", "🇷🇺 Русский")
        ]
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "person.2.circle")
                            .foregroundColor(.blue)
                        Text(loc.t("saved_playlists"))
                            .font(.headline)
                            .foregroundColor(.white)
                    }

                    Text(loc.t("switch_playlist"))
                        .font(.caption)
                        .foregroundColor(.gray)

                    Button(action: onSwitchPlaylist) {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .foregroundColor(.white)
                            Text(loc.t("switch_playlist"))
                                .font(.headline)
                                .foregroundColor(.white)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(.white.opacity(0.65))
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(Color.blue.opacity(0.75))
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08))
                .cornerRadius(12)

                // Language Section
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "globe")
                            .foregroundColor(.blue)
                        Text(loc.t("language"))
                            .font(.headline)
                            .foregroundColor(.white)
                    }
                    
                    Picker(loc.t("language"), selection: $loc.language) {
                        ForEach(sortedLanguages, id: \.0) { item in
                            Text(item.1).tag(item.0)
                        }
                    }
                    .pickerStyle(.menu)
                    .accentColor(.blue)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08))
                .cornerRadius(12)
                
                
                // Buffer Size Section
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "speedometer")
                            .foregroundColor(.blue)
                        Text(loc.t("buffer_size"))
                            .font(.headline)
                            .foregroundColor(.white)
                    }
                    
                    Text(loc.t("buffer_desc"))
                        .font(.caption)
                        .foregroundColor(.gray)
                    
                    Picker("", selection: $bufferSize) {
                        Text(loc.t("small")).tag(1000)
                        Text(loc.t("medium")).tag(3000)
                        Text(loc.t("large")).tag(5000)
                    }
                    .pickerStyle(.segmented)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08))
                .cornerRadius(12)
                
                Spacer(minLength: 30)
                
                // Logout Button
                Button(action: onLogout) {
                    HStack {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                        Text(loc.t("logout"))
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.red.opacity(0.7))
                    .cornerRadius(12)
                }
                
                // Version
                Text("Arkmate TV iOS v1.2")
                    .font(.caption)
                    .foregroundColor(.gray)
                    .padding(.top, 10)
            }
            .padding(20)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}
