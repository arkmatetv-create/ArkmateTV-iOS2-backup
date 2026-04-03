import SwiftUI

#if !targetEnvironment(simulator)
import MobileVLCKit
#endif

// MARK: - Player View
struct PlayerView: View {
    let stream: XtreamStream
    let credentials: XtreamCredentials
    let onDismiss: () -> Void
    
    @StateObject private var viewModel = UnifiedPlayerViewModel()
    @ObservedObject private var loc = LocalizationManager.shared
    @State private var showControls = true
    @State private var brightness: Double = Double(UIScreen.main.brightness)
    @State private var volume: Double = 0.5
    @State private var hideControlsTask: Task<Void, Never>?
    
    // Accent color for UI consistency
    private let accentBlue = Color(red: 0.2, green: 0.5, blue: 1.0)
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Video Layer
                Color.black.ignoresSafeArea()
                
                #if targetEnvironment(simulator)
                if let player = viewModel.player {
                    AVPlayerUIView(player: player)
                        .ignoresSafeArea()
                }
                #else
                VLCPlayerUIView(mediaPlayer: viewModel.mediaPlayer)
                    .ignoresSafeArea()
                #endif
                
                // Controls Overlay
                if showControls {
                    controlsOverlay(geometry: geometry)
                        .transition(.opacity)
                }
                
                // Loading Indicator
                if viewModel.isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(2)
                }
                
                // Error Message
                if let error = viewModel.errorMessage {
                    VStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        Text(error)
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding()
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls.toggle()
                }
                if showControls {
                    scheduleHideControls()
                }
            }
        }
        .onAppear {
            playStream()
            brightness = Double(UIScreen.main.brightness)
        }
        .onDisappear {
            viewModel.stop()
        }
        .statusBar(hidden: true)
        .onChange(of: brightness) { _, newValue in
            UIScreen.main.brightness = CGFloat(newValue)
        }
    }
    
    // MARK: - Controls Overlay
    @ViewBuilder
    private func controlsOverlay(geometry: GeometryProxy) -> some View {
        let safeArea = geometry.safeAreaInsets
        let sliderHeight = geometry.size.height * 0.5 // Slider boyutu ekrana göre ayarlı
        
        ZStack {
            // Gradient background
            VStack {
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 100)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 150)
            }
            .ignoresSafeArea()
            
            // Content
            HStack(spacing: 0) {
                // Left: Brightness Slider (Safe area aware)
                VStack {
                    Image(systemName: "sun.max.fill")
                        .foregroundColor(accentBlue)
                        .font(.system(size: 16))
                    
                    // Custom vertical slider
                    GeometryReader { sliderGeo in
                        ZStack(alignment: .bottom) {
                            // Track
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.3))
                                .frame(width: 6)
                            
                            // Fill
                            RoundedRectangle(cornerRadius: 4)
                                .fill(accentBlue)
                                .frame(width: 6, height: sliderGeo.size.height * brightness)
                        }
                        .frame(maxWidth: .infinity)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let percent = 1 - (value.location.y / sliderGeo.size.height)
                                    brightness = min(max(percent, 0), 1)
                                }
                        )
                    }
                    .frame(width: 30, height: sliderHeight)
                    
                    Image(systemName: "sun.min.fill")
                        .foregroundColor(accentBlue.opacity(0.6))
                        .font(.system(size: 12))
                }
                .padding(.leading, safeArea.leading + 20)
                .padding(.top, safeArea.top + 60)
                
                Spacer()
                
                // Center Area
                VStack {
                    // Top Bar
                    HStack {
                        Button(action: { viewModel.stop(); onDismiss() }) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .semibold))
                                Text(loc.t("close"))
                                    .font(.system(size: 16))
                            }
                            .foregroundColor(.white)
                        }
                        
                        Spacer()
                        
                        VStack(spacing: 2) {
                            Text(stream.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            
                            if stream.type == .live {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 6, height: 6)
                                    Text(loc.t("live_badge"))
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.red.opacity(0.8))
                                .cornerRadius(4)
                            }
                        }
                        
                        Spacer()
                        
                        // Channel list button (placeholder)
                        Button(action: {}) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(.top, safeArea.top + 10)
                    .padding(.horizontal, 20)
                    
                    Spacer()
                    
                    // Center Controls
                    HStack(spacing: 60) {
                        Button(action: { viewModel.skipBackward() }) {
                            Image(systemName: "gobackward.10")
                                .font(.system(size: 36))
                                .foregroundColor(.white)
                        }
                        
                        Button(action: { viewModel.togglePlayPause() }) {
                            Image(systemName: viewModel.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 70))
                                .foregroundColor(.white)
                        }
                        
                        Button(action: { viewModel.skipForward() }) {
                            Image(systemName: "goforward.10")
                                .font(.system(size: 36))
                                .foregroundColor(.white)
                        }
                    }
                    
                    Spacer()
                    
                    // Bottom Bar (Progress for VOD)
                    if stream.type != .live {
                        bottomProgressBar
                            .padding(.horizontal, 20)
                            .padding(.bottom, safeArea.bottom + 20)
                    } else {
                        bottomControlsBar
                            .padding(.horizontal, 20)
                            .padding(.bottom, safeArea.bottom + 20)
                    }
                }
                
                Spacer()
                
                // Right: Volume Slider (Safe area aware)
                VStack {
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundColor(.white)
                        .font(.system(size: 14))
                    
                    Text("\(Int(volume * 100))")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                    
                    // Custom vertical slider
                    GeometryReader { sliderGeo in
                        ZStack(alignment: .bottom) {
                            // Track
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.3))
                                .frame(width: 6)
                            
                            // Fill
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white)
                                .frame(width: 6, height: sliderGeo.size.height * volume)
                        }
                        .frame(maxWidth: .infinity)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let percent = 1 - (value.location.y / sliderGeo.size.height)
                                    volume = min(max(percent, 0), 1)
                                    // TODO: Apply volume to player
                                }
                        )
                    }
                    .frame(width: 30, height: sliderHeight)
                }
                .padding(.trailing, safeArea.trailing + 20)
                .padding(.top, safeArea.top + 60)
            }
        }
    }
    
    // MARK: - Bottom Progress Bar (VOD)
    private var bottomProgressBar: some View {
        VStack(spacing: 8) {
            Slider(value: Binding(
                get: { Double(viewModel.progress) },
                set: { viewModel.seek(to: Float($0)) }
            ), in: 0...1)
            .accentColor(accentBlue)
            
            HStack {
                Text(viewModel.currentTimeString)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                Spacer()
                Text(viewModel.durationString)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
            }
        }
    }
    
    // MARK: - Bottom Controls Bar (Live)
    private var bottomControlsBar: some View {
        HStack {
            Text(stream.name)
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.8))
                .lineLimit(1)
            
            Spacer()
            
            HStack(spacing: 16) {
                // EPG Button
                Button(action: {}) {
                    Image(systemName: "text.badge.star")
                        .font(.system(size: 20))
                }
                
                // Audio/Subtitle
                Button(action: {}) {
                    HStack(spacing: 4) {
                        Image(systemName: "captions.bubble")
                        Text(loc.t("audio_subtitle"))
                            .font(.system(size: 13))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.2))
                    .cornerRadius(6)
                }
                
                // AirPlay
                Button(action: {}) {
                    Image(systemName: "airplayvideo")
                        .font(.system(size: 20))
                }
            }
            .foregroundColor(.white)
        }
    }
    
    // MARK: - Helpers
    private func playStream() {
        guard let url = NetworkManager.shared.buildStreamURL(stream: stream, credentials: credentials) else {
            viewModel.errorMessage = loc.t("url_build_failed")
            return
        }
        viewModel.play(url: url)
        scheduleHideControls()
    }
    
    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.3)) {
                        showControls = false
                    }
                }
            }
        }
    }
}
