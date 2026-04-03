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
    @State private var rememberLogin = true
    
    private let accentBlue = Color(red: 0.16, green: 0.56, blue: 1.0)
    private let panelBackground = Color(red: 0.03, green: 0.05, blue: 0.12)
    
    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [
                    Color(red: 0.02, green: 0.05, blue: 0.15),
                    Color(red: 0.05, green: 0.1, blue: 0.25),
                    Color.black
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            Circle()
                .fill(Color.blue.opacity(0.15))
                .frame(width: 300, height: 300)
                .blur(radius: 60)
                .offset(x: -150, y: -250)
            
            Circle()
                .fill(Color.cyan.opacity(0.1))
                .frame(width: 400, height: 400)
                .blur(radius: 80)
                .offset(x: 150, y: 200)
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    Spacer(minLength: 26)
                    
                    VStack(spacing: 24) {
                        VStack(spacing: 8) {
                            Image("AppLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 80, height: 80)
                                .shadow(color: .blue.opacity(0.4), radius: 10)
                            
                            Text("ARKMATE TV")
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                            
                            Text(loc.t("iptv_player"))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .tracking(4)
                                .foregroundColor(.gray)
                        }
                        .frame(maxWidth: .infinity)
                        
                        VStack(spacing: 16) {
                            LoginLabeledTextField(
                                title: loc.t("player_name"),
                                placeholder: loc.t("player_name_hint"),
                                text: $playerName
                            )
                            
                            LoginLabeledTextField(
                                title: loc.t("server_url"),
                                placeholder: loc.t("server_url_hint"),
                                text: $serverURL
                            )
                            
                            LoginLabeledTextField(
                                title: loc.t("username"),
                                placeholder: loc.t("username"),
                                text: $username
                            )
                            
                            LoginLabeledPasswordField(
                                title: loc.t("password"),
                                placeholder: loc.t("password"),
                                text: $password,
                                showPassword: $showPassword
                            )
                            
                            Button(action: { rememberLogin.toggle() }) {
                                HStack(spacing: 10) {
                                    Image(systemName: rememberLogin ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 16))
                                        .foregroundColor(rememberLogin ? .blue : .gray)
                                    Text(loc.t("auto_login"))
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        
                        if !authVM.playlists.isEmpty {
                            playlistSelector
                        }
                        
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
                                        .scaleEffect(0.8)
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                }
                                Text(loc.t("login_action"))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                LinearGradient(
                                    gradient: Gradient(colors: authVM.isLoading ? [.gray] : [Color.blue, Color.blue.opacity(0.7)]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .cornerRadius(10)
                            .shadow(color: .blue.opacity(0.3), radius: 10)
                        }
                        .disabled(authVM.isLoading || !isFormValid)
                        
                        if let error = authVM.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red.opacity(0.94))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(30)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.black.opacity(0.6))
                            .background(
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(Color.blue.opacity(0.2), lineWidth: 1)
                            )
                    )
                    .shadow(color: .black.opacity(0.5), radius: 30)
                    .frame(maxWidth: 450)
                    .padding(.horizontal, 20)
                    
                    Text("v1.2")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.45))
                        .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }
        .onAppear {
            serverURL = authVM.savedServerURL
            username = authVM.savedUsername
            password = authVM.savedPassword
            playerName = authVM.savedPlayerName
        }
    }
    
    private var playlistSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc.t("saved_playlists"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.58))
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(authVM.playlists) { profile in
                        HStack(spacing: 6) {
                            Button(action: { loadPlaylist(profile) }) {
                                Text(profile.playerName.isEmpty ? profile.username : profile.playerName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        currentSelectionID == profile.id
                                        ? accentBlue.opacity(0.70)
                                        : Color.white.opacity(0.12)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            
                            Button(action: { removePlaylist(profile) }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.white.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(loc.t("remove"))
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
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

struct LoginLabeledTextField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.gray)
            
            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(.gray.opacity(0.5)))
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(10)
                .background(Color.white.opacity(0.1))
                .cornerRadius(6)
                .foregroundColor(.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(text.isEmpty ? Color.white.opacity(0.1) : Color.white.opacity(0.3), lineWidth: 1)
                )
        }
    }
}

struct LoginLabeledPasswordField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    @Binding var showPassword: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.gray)
            
            HStack(spacing: 8) {
                if showPassword {
                    TextField("", text: $text, prompt: Text(placeholder).foregroundColor(.gray.opacity(0.5)))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                } else {
                    SecureField("", text: $text, prompt: Text(placeholder).foregroundColor(.gray.opacity(0.5)))
                }
                
                Button(action: { showPassword.toggle() }) {
                    Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                        .foregroundColor(.gray)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(Color.white.opacity(0.1))
            .foregroundColor(.white)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(text.isEmpty ? Color.white.opacity(0.1) : Color.white.opacity(0.3), lineWidth: 1)
            )
        }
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
