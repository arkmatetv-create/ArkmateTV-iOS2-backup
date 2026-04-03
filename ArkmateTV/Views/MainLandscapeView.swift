import SwiftUI
import Combine

// MARK: - Main Landscape Layout
struct MainLandscapeView: View {
    let credentials: XtreamCredentials
    let onLogout: () -> Void
    let onSwitchPlaylist: () -> Void
    @ObservedObject var authVM: AuthViewModel
    
    // Sidebar State
    @State private var showSidebar = true
    @State private var expandedSection: MenuSection? = .live // Default open Live
    @State private var showPlaylistMenu = false
    @State private var showNewPlaylistForm = false
    
    // Content State
    @State private var selectedTab: MenuSection = .live
    @State private var sectionSelections: [MenuSection: XtreamCategory] = [:]
    
    // Data
    @State private var liveCategories: [XtreamCategory] = []
    @State private var movieCategories: [XtreamCategory] = []
    @State private var seriesCategories: [XtreamCategory] = []
    
    @ObservedObject private var loc = LocalizationManager.shared
    @ObservedObject private var favManager = FavoritesManager.shared
    @ObservedObject private var historyManager = HistoryManager.shared
    
    enum MenuSection: String, CaseIterable {
        case live, movies, series, settings
        
        var icon: String {
            switch self {
            case .live: return "tv"
            case .movies: return "film"
            case .series: return "play.rectangle.on.rectangle"
            case .settings: return "gear"
            }
        }
    }
    
    var body: some View {
        GeometryReader { geometry in
            let leadingSafeArea = geometry.safeAreaInsets.leading
            
            HStack(spacing: 0) {
                // 1. Sidebar (Accordion Style)
                if showSidebar {
                    sidebarView(leadingSafeArea: leadingSafeArea)
                        .frame(width: 280 + leadingSafeArea) // Sidebar + çentik alanı
                        .transition(.move(edge: .leading))
                        .zIndex(1)
                }
                
                // 2. Main Content Area
                VStack(spacing: 0) {
                    
                    // Content Switcher
                    Group {
                        switch selectedTab {
                        case .live:
                            LiveStreamListView(
                                credentials: credentials,
                                category: currentSelectedCategory,
                                allCategories: liveCategories,
                                onGoHome: {
                                    selectedTab = .live
                                    expandedSection = .live
                                    if let homeCategory = defaultCategory(for: .live) {
                                        sectionSelections[.live] = homeCategory
                                    }
                                },
                                onSwitchPlaylist: onSwitchPlaylist
                            )
                        case .movies:
                            VodStreamGridView(credentials: credentials, category: currentSelectedCategory, type: .movie)
                        case .series:
                            VodStreamGridView(credentials: credentials, category: currentSelectedCategory, type: .series)
                        case .settings:
                            SettingsView(
                                onSwitchPlaylist: {
                                    showPlaylistMenu = true
                                },
                                onLogout: onLogout
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(contentIdentity)
                }
            }
            .ignoresSafeArea()
            .overlay(
                Group {
                    if showPlaylistMenu {
                        PlaylistSelectionPopup(
                            authVM: authVM,
                            onClose: { showPlaylistMenu = false },
                            onAddNew: {
                                showPlaylistMenu = false
                                withAnimation { showNewPlaylistForm = true }
                            }
                        )
                    }
                    if showNewPlaylistForm {
                        InAppLoginView(
                            authVM: authVM,
                            onClose: { showNewPlaylistForm = false }
                        )
                    }
                }
            )
        }
        .background(Color.black.ignoresSafeArea())
        .task {
            await loadCategories()
        }
    }
    
    // MARK: - Sidebar
    
    func sidebarView(leadingSafeArea: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header (Compact without Clock)
            HStack(spacing: 14) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    
                HStack(spacing: 2) {
                    Text("Arkmate")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                    Text("TV")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.gray)
                }
                Spacer()
            }
            .padding(.vertical, 18)
            .padding(.leading, max(leadingSafeArea, 8) + 12)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // LIVE Section
                    AccordionSection(
                        title: loc.t("live"),
                        icon: "tv",
                        isExpanded: expandedSection == .live,
                        categories: liveCategories,
                        selectedCategory: selectedCategory(for: .live),
                        leadingSafeArea: leadingSafeArea
                    ) {
                        toggleSection(.live)
                    } onSelectCategory: { cat in
                        selectCategory(cat, section: .live)
                    } countProvider: { cat in
                        if cat.id == "__favorites__" { return favManager.favoritesCount(for: .live) }
                        if cat.id == "__history__" { return historyManager.getLiveHistory().count }
                        return nil
                    }
                    
                    // MOVIES Section
                    AccordionSection(
                        title: loc.t("movies"),
                        icon: "film",
                        isExpanded: expandedSection == .movies,
                        categories: movieCategories,
                        selectedCategory: selectedCategory(for: .movies),
                        leadingSafeArea: leadingSafeArea
                    ) {
                        toggleSection(.movies)
                    } onSelectCategory: { cat in
                        selectCategory(cat, section: .movies)
                    } countProvider: { cat in
                        if cat.id == "__favorites__" { return favManager.favoritesCount(for: .movie) }
                        if cat.id == "__history__" { return historyManager.getMovieHistory().count }
                        return nil
                    }
                    
                    // SERIES Section
                    AccordionSection(
                        title: loc.t("series"),
                        icon: "play.rectangle.on.rectangle",
                        isExpanded: expandedSection == .series,
                        categories: seriesCategories,
                        selectedCategory: selectedCategory(for: .series),
                        leadingSafeArea: leadingSafeArea
                    ) {
                        toggleSection(.series)
                    } onSelectCategory: { cat in
                        selectCategory(cat, section: .series)
                    } countProvider: { cat in
                        if cat.id == "__favorites__" { return favManager.favoritesCount(for: .series) }
                        if cat.id == "__history__" { return historyManager.getSeriesHistory().count }
                        return nil
                    }
                    
                    Divider().background(Color.gray).padding(.vertical)
                    
                    // Settings
                    Button(action: {
                        selectedTab = .settings
                        expandedSection = nil
                    }) {
                        HStack {
                            Image(systemName: "gear").frame(width: 24)
                            Text(loc.t("settings"))
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .padding(.leading, max(leadingSafeArea, 8))
                        .foregroundColor(selectedTab == .settings ? .blue : .white)
                        .background(selectedTab == .settings ? Color.white.opacity(0.1) : Color.clear)
                    }
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            
            HStack {
                Text("v1.2")
                    .font(.caption2)
                    .foregroundColor(.gray)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.leading, max(leadingSafeArea, 8))
            .padding(.bottom, 12)
        }
        .background(Color.black)
    }

    private var currentSelectedCategory: XtreamCategory? {
        selectedCategory(for: selectedTab)
    }

    private var contentIdentity: String {
        "\(selectedTab.rawValue)-\(currentSelectedCategory?.id ?? "root")"
    }

    // MARK: - Actions
    
    func toggleSection(_ section: MenuSection) {
        if expandedSection == section && selectedTab == section {
            expandedSection = nil
            return
        }

        expandedSection = section
        selectedTab = section

        if let preferred = preferredCategory(for: section) {
            sectionSelections[section] = preferred
        }
    }
    
    func selectCategory(_ cat: XtreamCategory, section: MenuSection) {
        selectedTab = section
        expandedSection = section
        sectionSelections[section] = cat
    }
    
    var contentTitle: String {
        if let cat = currentSelectedCategory {
            return "\(sectionTitle(selectedTab)) > \(cat.name)"
        }
        return sectionTitle(selectedTab)
    }
    
    func sectionTitle(_ section: MenuSection) -> String {
        switch section {
        case .live: return loc.t("live")
        case .movies: return loc.t("movies")
        case .series: return loc.t("series")
        case .settings: return loc.t("settings")
        }
    }
    
    func loadCategories() async {
        do {
            async let live = NetworkManager.shared.fetchLiveCategories(credentials: credentials)
            async let movies = NetworkManager.shared.fetchVodCategories(credentials: credentials)
            async let series = NetworkManager.shared.fetchSeriesCategories(credentials: credentials)
            
            (liveCategories, movieCategories, seriesCategories) = try await (live, movies, series)
            
            // Add Special Categories to each section
            let favCatLive = XtreamCategory(id: "__favorites__", name: "❤️ \(loc.t("favorites"))", parentId: 0)
            let historyCatLive = XtreamCategory(id: "__history__", name: "🕒 \(loc.t("history"))", parentId: 0)
            
            let favCatMovies = XtreamCategory(id: "__favorites__", name: "❤️ \(loc.t("favorites"))", parentId: 0)
            let newCatMovies = XtreamCategory(id: "__newest__", name: "🆕 \(loc.t("newly_added"))", parentId: 0)
            let historyCatMovies = XtreamCategory(id: "__history__", name: "🕒 \(loc.t("history"))", parentId: 0)
            
            let favCatSeries = XtreamCategory(id: "__favorites__", name: "❤️ \(loc.t("favorites"))", parentId: 0)
            let newCatSeries = XtreamCategory(id: "__newest__", name: "🆕 \(loc.t("newly_added"))", parentId: 0)
            let historyCatSeries = XtreamCategory(id: "__history__", name: "🕒 \(loc.t("history"))", parentId: 0)
            
            liveCategories.insert(contentsOf: [favCatLive, historyCatLive], at: 0)
            movieCategories.insert(contentsOf: [favCatMovies, newCatMovies, historyCatMovies], at: 0)
            seriesCategories.insert(contentsOf: [favCatSeries, newCatSeries, historyCatSeries], at: 0)

            synchronizeSelections()
            
        } catch {
            debugLog("Categories load error: \(error)")
        }
    }

    private func synchronizeSelections() {
        for section in [MenuSection.live, .movies, .series] {
            if let stored = sectionSelections[section],
               let matched = categories(for: section).first(where: { $0.id == stored.id }) {
                sectionSelections[section] = matched
            } else if let fallback = defaultCategory(for: section) {
                sectionSelections[section] = fallback
            } else {
                sectionSelections.removeValue(forKey: section)
            }
        }
    }

    private func categories(for section: MenuSection) -> [XtreamCategory] {
        switch section {
        case .live:
            return liveCategories
        case .movies:
            return movieCategories
        case .series:
            return seriesCategories
        case .settings:
            return []
        }
    }

    private func selectedCategory(for section: MenuSection) -> XtreamCategory? {
        guard let stored = sectionSelections[section] else { return nil }
        return categories(for: section).first(where: { $0.id == stored.id })
    }

    private func preferredCategory(for section: MenuSection) -> XtreamCategory? {
        selectedCategory(for: section) ?? defaultCategory(for: section)
    }

    private func defaultCategory(for section: MenuSection) -> XtreamCategory? {
        let availableCategories = categories(for: section)

        switch section {
        case .live:
            return availableCategories.first(where: { !isSpecialCategory($0.id) }) ?? availableCategories.first
        case .movies, .series:
            return availableCategories.first(where: { $0.id == "__newest__" })
                ?? availableCategories.first(where: { !isSpecialCategory($0.id) })
                ?? availableCategories.first
        case .settings:
            return nil
        }
    }

    private func isSpecialCategory(_ id: String) -> Bool {
        id.hasPrefix("__")
    }
}

// MARK: - Accordion Component
struct AccordionSection: View {
    let title: String
    let icon: String
    let isExpanded: Bool
    let categories: [XtreamCategory]
    let selectedCategory: XtreamCategory?
    var leadingSafeArea: CGFloat = 0
    var showsHeader: Bool = true
    let onToggle: () -> Void
    let onSelectCategory: (XtreamCategory) -> Void
    var countProvider: ((XtreamCategory) -> Int?)? = nil
    @ObservedObject private var loc = LocalizationManager.shared
    
    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                sectionHeader
            }

            if isExpanded {
                if categories.isEmpty {
                    Text(loc.t("loading"))
                        .font(.subheadline)
                        .foregroundColor(.gray)
                        .padding()
                        .padding(.leading, max(leadingSafeArea, 8))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(categories) { cat in
                        Button(action: { onSelectCategory(cat) }) {
                            HStack {
                                Text(cat.name)
                                    .font(.system(size: 16))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)

                                if let count = countProvider?(cat), count > 0 {
                                    Text("(\(count))")
                                        .font(.system(size: 14))
                                        .foregroundColor(.gray)
                                }
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .padding(.leading, max(leadingSafeArea, 8) + 36)
                            .padding(.trailing, 16)
                            .foregroundColor(selectedCategory?.id == cat.id ? .blue : .gray)
                            .background(selectedCategory?.id == cat.id ? Color.white.opacity(0.1) : Color.clear)
                        }
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private var sectionHeader: some View {
        Button(action: onToggle) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(width: 28)
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .rotationEffect(isExpanded ? .degrees(90) : .degrees(0))
                    .font(.system(size: 14))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            .padding(.leading, max(leadingSafeArea, 8) + 8)
            .padding(.trailing, 16)
            .foregroundColor(.white)
            .background(Color.black)
        }
        .contentShape(Rectangle())
        .buttonStyle(.plain)
    }
}

// MARK: - In-App Playlist Switcher
struct PlaylistSelectionPopup: View {
    @ObservedObject var authVM: AuthViewModel
    var onClose: () -> Void
    var onAddNew: () -> Void
    @ObservedObject private var loc = LocalizationManager.shared
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
            
            VStack(spacing: 20) {
                HStack {
                    Text(loc.t("saved_playlists"))
                        .font(.title3.bold())
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.gray)
                    }
                }
                
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(authVM.playlists) { profile in
                            Button(action: {
                                onClose()
                                // Login ile credential refresh yap
                                Task {
                                    await authVM.login(
                                        url: profile.url,
                                        username: profile.username,
                                        password: profile.password,
                                        playerName: profile.playerName
                                    )
                                }
                            }) {
                                HStack(spacing: 16) {
                                    Image(systemName: "play.tv.fill")
                                        .font(.title2)
                                        .foregroundColor(Color(red: 0.2, green: 0.5, blue: 1.0))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(profile.playerName.isEmpty ? profile.username : profile.playerName)
                                            .font(.headline)
                                            .foregroundColor(.white)
                                        Text(profile.url)
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if authVM.credentials?.url == profile.url && authVM.credentials?.username == profile.username {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.green)
                                            .font(.title3)
                                    }
                                }
                                .padding()
                                .background(Color.white.opacity(0.1))
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // New Playlist Option goes back to Login wrapper
                        Button(action: {
                            onAddNew()
                        }) {
                            HStack(spacing: 16) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.white)
                                Text(loc.t("add_new_playlist"))
                                    .font(.headline)
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            .padding()
                            .background(Color.green.opacity(0.3))
                            .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                    }
                }
                .frame(maxHeight: 320)
            }
            .padding(24)
            .background(Color(red: 0.12, green: 0.12, blue: 0.18))
            .cornerRadius(20)
            .frame(width: 420)
            .shadow(radius: 20)
        }
    }
}

// MARK: - In-App Add New Playlist Form
struct InAppLoginView: View {
    @ObservedObject var authVM: AuthViewModel
    var onClose: () -> Void
    @ObservedObject private var loc = LocalizationManager.shared
    
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var playerName = ""
    @State private var showPassword = false
    
    // Application theme colors
    private let accentBlue = Color(red: 0.2, green: 0.5, blue: 1.0)
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.8)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
            
            VStack(spacing: 20) {
                HStack {
                    Text(loc.t("add_new_playlist"))
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.gray)
                    }
                }
                
                VStack(spacing: 16) {
                    CustomTextField(
                        placeholder: loc.t("player_name"),
                        icon: "play.rectangle",
                        text: $playerName,
                        accentColor: accentBlue
                    )
                    
                    CustomTextField(
                        placeholder: loc.t("server_url_hint"),
                        icon: "server.rack",
                        text: $serverURL,
                        accentColor: accentBlue
                    )
                    
                    CustomTextField(
                        placeholder: loc.t("username"),
                        icon: "person",
                        text: $username,
                        accentColor: accentBlue
                    )
                    
                    PasswordTextField(
                        placeholder: loc.t("password"),
                        text: $password,
                        showPassword: $showPassword,
                        accentColor: accentBlue
                    )
                }
                
                Button(action: {
                    Task {
                        await authVM.login(
                            url: serverURL,
                            username: username,
                            password: password,
                            playerName: playerName
                        )
                        if authVM.errorMessage == nil {
                            onClose()
                        }
                    }
                }) {
                    HStack {
                        if authVM.isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text(loc.t("connect"))
                                .font(.system(size: 18, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(isFormValid ? accentBlue : accentBlue.opacity(0.4))
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(authVM.isLoading || !isFormValid)
                
                if let error = authVM.errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(32)
            .background(Color(red: 0.12, green: 0.12, blue: 0.18))
            .cornerRadius(24)
            .frame(maxWidth: 450)
            .shadow(radius: 20)
        }
    }
    
    private var isFormValid: Bool {
        !serverURL.isEmpty && !username.isEmpty && !password.isEmpty
    }
}
