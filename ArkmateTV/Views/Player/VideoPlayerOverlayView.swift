import SwiftUI
import AVKit
import UIKit
// MARK: - Modular Video Player Overlay
struct VideoPlayerOverlayView: View {
    // State Bindings (Driven by Parent)
    @Binding var isPlaying: Bool
    @Binding var isLocked: Bool
    @Binding var showControls: Bool
    @Binding var volume: Float
    @Binding var brightness: CGFloat
    @Binding var currentTime: Double
    @Binding var duration: Double
    @Binding var playbackSpeed: Float
    @Binding var isMuted: Bool

    // Data
    let title: String
    let subtitle: String?
    let isLive: Bool
    let nextProgram: String?
    let aspectRatioLabel: String
    let channelIcon: URL? // Added Channel Icon

    // Actions
    var onPlayPause: () -> Void
    var onSeekForward: () -> Void
    var onSeekBackward: () -> Void
    var onNextChannel: () -> Void
    var onPrevChannel: () -> Void
    var onToggleLock: () -> Void
    var onDismiss: () -> Void
    var onShowChannelList: () -> Void
    var onShowCastDevices: () -> Void
    var onShowAudioSubtitles: () -> Void
    var onShowEPG: () -> Void
    var onShowSettings: () -> Void
    var onCycleAspectRatio: () -> Void
    var onCyclePlaybackSpeed: () -> Void
    var onSeekTo: (Double) -> Void
    var onToggleMute: () -> Void

    var body: some View {
        ZStack {
            if showControls {
                Color.black.opacity(0.3)
                    .edgesIgnoringSafeArea(.all)
                    .transition(.opacity)

                VStack(spacing: 0) {
                    if !isLocked {
                        TopControlBar(
                            title: title,
                            subtitle: subtitle ?? "",
                            isLive: isLive,
                            onBack: onDismiss,
                            onLock: onToggleLock,
                            onShowSettings: onShowSettings,
                            onShowChannelList: onShowChannelList,
                            onShowCastDevices: onShowCastDevices,
                            onShowEPG: onShowEPG
                        )
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    Spacer()

                    if !isLocked {
                        CenterControlsView(
                            isPlaying: $isPlaying,
                            isLive: isLive,
                            volume: $volume,
                            brightness: $brightness,
                            isMuted: $isMuted,
                            onPlayPause: onPlayPause,
                            onNext: onNextChannel,
                            onPrev: onPrevChannel,
                            onSeekForward: onSeekForward,
                            onSeekBackward: onSeekBackward,
                            onToggleMute: onToggleMute
                        )
                        .transition(.scale.combined(with: .opacity))
                    } else {
                        LockedStateView(onUnlock: onToggleLock)
                    }

                    Spacer()

                    if !isLocked {
                        if isLive {
                            LiveBottomControlBar(
                                channelIcon: channelIcon,
                                currentProgram: subtitle ?? "",
                                nextProgram: nextProgram ?? "",
                                currentTime: currentTime,
                                duration: duration,
                                aspectRatioLabel: aspectRatioLabel,
                                onShowChannelList: onShowChannelList,
                                onCycleAspectRatio: onCycleAspectRatio,
                                onCyclePlaybackSpeed: onCyclePlaybackSpeed
                            )
                            .transition(.move(edge: .bottom))
                        } else {
                            VODBottomControlBar(
                                currentTime: currentTime,
                                duration: duration,
                                playbackSpeed: playbackSpeed,
                                aspectRatioLabel: aspectRatioLabel,
                                onSeekTo: onSeekTo,
                                onShowAudioSubtitles: onShowAudioSubtitles,
                                onCycleAspectRatio: onCycleAspectRatio,
                                onCyclePlaybackSpeed: onCyclePlaybackSpeed
                            )
                            .transition(.move(edge: .bottom))
                        }
                    }
                }
                .padding(.horizontal, isLive ? 0 : 20)
                .padding(.vertical, 10)
                .edgesIgnoringSafeArea(isLive ? .bottom : [])
            }
        }
    }
}

// MARK: - Top Control Bar
struct TopControlBar: View {
    let title: String
    let subtitle: String
    let isLive: Bool
    let onBack: () -> Void
    let onLock: () -> Void
    let onShowSettings: () -> Void
    let onShowChannelList: () -> Void
    let onShowCastDevices: () -> Void
    let onShowEPG: () -> Void

    @ObservedObject private var loc = LocalizationManager.shared
    var body: some View {
        HStack(alignment: .center) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
            }

            if !isLive {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .shadow(radius: 2)
                    .lineLimit(1)
                    .padding(.leading, 8)
            } else {
                VStack(alignment: .leading) {
                    Text(title) // Channel Name
                        .font(.headline)
                        .foregroundColor(.white)
                    if !subtitle.isEmpty {
                        Text(subtitle) // Program Name
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                .padding(.leading, 8)
            }
            
            Spacer()

            HStack(spacing: 20) {
                // Left icon now toggles EPG panel.
                Button(action: onShowEPG) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }

                Button(action: onShowCastDevices) {
                    Image(systemName: "tv.badge.wifi")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }

                AirPlayRoutePickerButton()
                    .frame(width: 38, height: 38)
                
                Button(action: onLock) {
                    Image(systemName: "lock.open")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }
                
                Button(action: onShowSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }
}

struct AirPlayRoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let routePickerView = AVRoutePickerView(frame: .zero)
        routePickerView.backgroundColor = .clear
        routePickerView.tintColor = .white
        routePickerView.activeTintColor = UIColor(red: 0.20, green: 0.50, blue: 1.00, alpha: 1.0)
        if #available(iOS 13.0, *) {
            routePickerView.prioritizesVideoDevices = true
        }
        return routePickerView
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .white
        uiView.activeTintColor = UIColor(red: 0.20, green: 0.50, blue: 1.00, alpha: 1.0)
    }
}

// MARK: - Center Controls
struct CenterControlsView: View {
    @Binding var isPlaying: Bool
    let isLive: Bool
    @Binding var volume: Float
    @Binding var brightness: CGFloat
    @Binding var isMuted: Bool

    var onPlayPause: () -> Void
    var onNext: () -> Void
    var onPrev: () -> Void
    var onSeekForward: () -> Void
    var onSeekBackward: () -> Void
    var onToggleMute: () -> Void

    var body: some View {
        HStack {
            VerticalSlider(
                value: Binding(
                    get: { Double(brightness) },
                    set: {
                        brightness = CGFloat($0)
                    }
                ),
                icon: "sun.max.fill",
                color: Color(red: 0.20, green: 0.50, blue: 1.00)
            )
            .frame(width: 40, height: 180)
            .padding(.leading, 30)
            
            Spacer()
            
            if isLive {
                HStack(spacing: 140) {
                    Button(action: onPrev) {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 38))
                            .foregroundColor(.white)
                    }

                    Button(action: onPlayPause) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 58))
                            .foregroundColor(.white)
                    }

                    Button(action: onNext) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 38))
                            .foregroundColor(.white)
                    }
                }
            } else {
                HStack(spacing: 50) {
                    Button(action: onSeekBackward) {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 35))
                            .foregroundColor(.white)
                    }

                    Button(action: onPlayPause) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 55))
                            .foregroundColor(.white)
                    }

                    Button(action: onSeekForward) {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 35))
                            .foregroundColor(.white)
                    }
                }
            }

            Spacer()

            VerticalSlider(
                value: Binding(
                    get: { Double(volume) / 100.0 },
                    set: { volume = Float($0 * 100.0) }
                ),
                icon: isMuted || volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                color: Color(red: 0.20, green: 0.50, blue: 1.00),
                onIconTap: onToggleMute
            )
            .frame(width: 40, height: 180)
            .padding(.trailing, 30)
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - VOD Bottom Bar
struct VODBottomControlBar: View {
    let currentTime: Double
    let duration: Double
    let playbackSpeed: Float
    let aspectRatioLabel: String
    
    var onSeekTo: (Double) -> Void
    var onShowAudioSubtitles: () -> Void
    var onCycleAspectRatio: () -> Void
    var onCyclePlaybackSpeed: () -> Void
    
    @ObservedObject private var loc = LocalizationManager.shared
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(formatTime(currentTime))
                Spacer()
                Text(formatTime(duration))
            }
            .font(.caption)
            .foregroundColor(.white)
            .monospacedDigit()
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.gray.opacity(0.5))
                        .frame(height: 4)
                        .cornerRadius(2)

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: calcWidth(geo.size.width, current: currentTime, total: duration), height: 4)
                        .cornerRadius(2)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 14, height: 14)
                        .offset(x: calcWidth(geo.size.width, current: currentTime, total: duration) - 7)
                }
                .frame(height: 20)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let pct = value.location.x / geo.size.width
                            onSeekTo(max(0, min(1, pct)) * duration)
                        }
                        .onEnded { value in
                            let pct = value.location.x / geo.size.width
                            onSeekTo(max(0, min(1, pct)) * duration)
                        }
                )
            }
            .frame(height: 20)
            
            HStack(spacing: 30) {
                Spacer()

                Button(action: onShowAudioSubtitles) {
                    HStack(spacing: 6) {
                        Image(systemName: "captions.bubble")
                        Text(loc.t("audio_subtitle"))
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                }

                Button(action: onCycleAspectRatio) {
                    HStack(spacing: 6) {
                        Image(systemName: "aspectratio")
                        Text(loc.t("aspect_ratio"))
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                }
                
                Button(action: onCyclePlaybackSpeed) {
                    HStack(spacing: 6) {
                        Image(systemName: "speedometer")
                        Text("\(loc.t("speed")) (\(String(format: "%.1gx", playbackSpeed)))")
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                }
                
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }
}

// MARK: - Live Bottom Bar
struct LiveBottomControlBar: View {
    let channelIcon: URL?
    let currentProgram: String
    let nextProgram: String
    let currentTime: Double
    let duration: Double
    let aspectRatioLabel: String
    
    var onShowChannelList: () -> Void
    var onCycleAspectRatio: () -> Void
    var onCyclePlaybackSpeed: () -> Void
    
    @ObservedObject private var loc = LocalizationManager.shared

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 16) {
                if let url = channelIcon {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().aspectRatio(contentMode: .fit)
                        default:
                            Image(systemName: "tv")
                                .font(.system(size: 30))
                                .foregroundColor(.gray)
                        }
                    }
                    .frame(width: 50, height: 50)
                    .background(Color.white.opacity(0.1))
                    .cornerRadius(8)
                } else {
                    Image(systemName: "tv.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(8)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    HStack {
                        Text("\(loc.t("now_playing")): \(currentProgram.isEmpty ? loc.t("no_info") : currentProgram)")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }

                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.gray.opacity(0.4)).frame(height: 3)
                        Rectangle().fill(Color.orange).frame(width: 80, height: 3)
                    }
                    .frame(width: 200, height: 3)

                    Text("\(loc.t("next")): \(nextProgram.isEmpty ? loc.t("no_info") : nextProgram)")
                        .font(.caption)
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 30) {
                Spacer()

                Button(action: onShowChannelList) {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet")
                        Text(loc.t("channel_list"))
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                }

                Button(action: onCycleAspectRatio) {
                    HStack(spacing: 6) {
                        Image(systemName: "aspectratio")
                        Text(loc.t("aspect_ratio"))
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 28)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        )
    }
}

// MARK: - Helpers & Generic Components

struct LockedStateView: View {
    let onUnlock: () -> Void
    @ObservedObject private var loc = LocalizationManager.shared

    var body: some View {
        Button(action: onUnlock) {
            VStack {
                Image(systemName: "lock.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.white)
                    .padding()
                    .background(Circle().fill(Color.black.opacity(0.5)))
                Text(loc.t("screen_locked"))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.8))
            }
        }
    }
}

struct VerticalSlider: View {
    @Binding var value: Double // 0.0 to 1.0
    var icon: String
    var color: Color
    var onIconTap: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(color)
                .padding(.bottom, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                    onIconTap?()
                }

            GeometryReader { sliderGeo in
                let sliderHeight = max(sliderGeo.size.height, 1)
                let clampedValue = min(max(value, 0), 1)

                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.3))
                        .frame(width: 6)

                    RoundedRectangle(cornerRadius: 4)
                        .fill(color == .white ? Color.white : color)
                        .frame(width: 6, height: sliderHeight * clampedValue)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let percent = 1 - (drag.location.y / sliderHeight)
                            value = min(max(percent, 0), 1)
                        }
                )
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private func calcWidth(_ width: CGFloat, current: Double, total: Double) -> CGFloat {
    guard total > 0 else { return 0 }
    let pct = current / total
    return width * CGFloat(max(0, min(1, pct)))
}

private func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "00:00" }
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60

    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%02d:%02d", m, s)
}
