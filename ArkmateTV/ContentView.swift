import SwiftUI

// MARK: - Main Content View (Orchestrator)
struct ContentView: View {
    @StateObject private var authVM = AuthViewModel()
    @StateObject private var loc = LocalizationManager.shared
    @StateObject private var orientation = OrientationManager.shared
    
    var body: some View {
        Group {
            if authVM.isLoggedIn, let credentials = authVM.credentials {
                MainLandscapeView(
                    credentials: credentials,
                    onLogout: { authVM.logout() },
                    onSwitchPlaylist: { authVM.switchPlaylist() },
                    authVM: authVM
                )
                .id(credentials.url + credentials.username)
                    .defersSystemGestures(on: .all)
                    .onAppear {
                        // Force Landscape on Login Success
                        orientation.lockLandscape()
                    }
            } else {
                LoginView(authVM: authVM)
                    // Login ekranında portrait'a zorlamayı kaldır
                    // Sistem hangi yöndeyse o yönde kalsın
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Login View (Portrait)
struct LoginView: View {
    @ObservedObject var authVM: AuthViewModel
    @StateObject private var loc = LocalizationManager.shared
    
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var playerName = ""
    @State private var showPassword = false // Şifre göster/gizle
    
    // Uygulama içi tonlarla uyumlu renkler
    private let accentBlue = Color(red: 0.2, green: 0.5, blue: 1.0)
    private let backgroundDark = Color(red: 0.05, green: 0.05, blue: 0.1)
    private let cardBackground = Color(red: 0.12, green: 0.12, blue: 0.18)
    
    var body: some View {
        ZStack {
            // Background gradient - Uygulama içi tonlarla uyumlu
            LinearGradient(
                colors: [backgroundDark, Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 30) {
                    Spacer()
                        .frame(height: 60)
                    
                    // Logo
                    VStack(spacing: 8) {
                        Image(systemName: "tv.fill")
                            .font(.system(size: 70))
                            .foregroundColor(accentBlue)
                        Text("Arkmate TV")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .padding(.bottom, 30)
                    
                    // Form
                    VStack(spacing: 16) {
                        CustomTextField(
                            placeholder: loc.t("player_name"),
                            icon: "play.rectangle",
                            text: $playerName,
                            accentColor: accentBlue
                        )
                        
                        CustomTextField(
                            placeholder: loc.t("server_url"),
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
                        
                        // Şifre alanı - göster/gizle butonu ile
                        PasswordTextField(
                            placeholder: loc.t("password"),
                            text: $password,
                            showPassword: $showPassword,
                            accentColor: accentBlue
                        )
                    }
                    .padding(.horizontal, 32)
                    
                    if !authVM.playlists.isEmpty {
                        playlistSelector
                    }
                    
                    // Login Button
                    Button(action: {
                        Task {
                            await authVM.login(
                                url: serverURL,
                                username: username,
                                password: password,
                                playerName: playerName
                            )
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
                        .background(
                            isFormValid ? accentBlue : accentBlue.opacity(0.4)
                        )
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                    .disabled(authVM.isLoading || !isFormValid)
                    .padding(.horizontal, 32)
                    
                    // Error Message
                    if let error = authVM.errorMessage {
                        Text(error)
                            .foregroundColor(.red)
                            .font(.caption)
                            .padding(.horizontal)
                            .multilineTextAlignment(.center)
                    }
                    
                    Spacer()
                    
                    // Version Info
                    Text("v1.2")
                        .font(.caption)
                        .foregroundColor(.gray.opacity(0.6))
                        .padding(.bottom, 20)
                }
            }
        }
        .onAppear {
            // Load saved credentials
            serverURL = authVM.savedServerURL
            username = authVM.savedUsername
            password = authVM.savedPassword
            playerName = authVM.savedPlayerName
        }
    }
    
    private var playlistSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc.t("saved_playlists"))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.gray)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(authVM.playlists) { profile in
                        HStack(spacing: 8) {
                            Button(action: { loadPlaylist(profile) }) {
                                Text(profile.playerName.isEmpty ? profile.username : profile.playerName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        (currentSelectionID == profile.id ? accentBlue : Color.white.opacity(0.12))
                                    )
                                    .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                            
                            Button(action: { removePlaylist(profile) }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.gray)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(loc.t("remove"))
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 32)
    }
    
    private var currentSelectionID: UUID? {
        authVM.playlists.first(where: {
            $0.url == serverURL &&
            $0.username == username &&
            $0.playerName == playerName
        })?.id
    }
    
    private func loadPlaylist(_ profile: PlaylistProfile) {
        authVM.selectPlaylist(profile)
        serverURL = profile.url
        username = profile.username
        password = profile.password
        playerName = profile.playerName
    }
    
    private func removePlaylist(_ profile: PlaylistProfile) {
        let wasSelected = currentSelectionID == profile.id
        authVM.deletePlaylist(profile)
        
        if wasSelected {
            if let next = authVM.playlists.first {
                loadPlaylist(next)
            } else {
                serverURL = ""
                username = ""
                password = ""
                playerName = ""
            }
        }
    }
    
    private var isFormValid: Bool {
        !serverURL.isEmpty && !username.isEmpty && !password.isEmpty
    }
}

// MARK: - Password TextField with Show/Hide Toggle
struct PasswordTextField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var showPassword: Bool
    var accentColor: Color = .blue
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock")
                .foregroundColor(accentColor.opacity(0.7))
                .frame(width: 24)
            
            if showPassword {
                TextField(placeholder, text: $text)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            } else {
                SecureField(placeholder, text: $text)
            }
            
            // Göster/Gizle butonu
            Button(action: { showPassword.toggle() }) {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .foregroundColor(.gray)
                    .frame(width: 24, height: 24)
            }
        }
        .padding()
        .background(Color.white.opacity(0.08))
        .cornerRadius(12)
        .foregroundColor(.white)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accentColor.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - Custom TextField
struct CustomTextField: View {
    let placeholder: String
    let icon: String
    @Binding var text: String
    var accentColor: Color = .blue
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(accentColor.opacity(0.7))
                .frame(width: 24)
            TextField(placeholder, text: $text)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
        .padding()
        .background(Color.white.opacity(0.08))
        .cornerRadius(12)
        .foregroundColor(.white)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accentColor.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - Old Custom Style (deprecated, kept for compatibility)
struct CustomTextFieldStyle: TextFieldStyle {
    let icon: String
    func _body(configuration: TextField<Self._Label>) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.gray)
            configuration
        }
        .padding()
        .background(Color.white.opacity(0.1))
        .cornerRadius(8)
        .foregroundColor(.white)
    }
}

#Preview {
    ContentView()
}
