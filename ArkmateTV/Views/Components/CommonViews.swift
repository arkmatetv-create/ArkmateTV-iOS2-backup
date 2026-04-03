import SwiftUI
import AVFoundation
import Combine

#if !targetEnvironment(simulator)
import MobileVLCKit
#endif

// MARK: - AVPlayer Container View
class AVPlayerContainerView: UIView {
    var player: AVPlayer? { get { playerLayer.player } set { playerLayer.player = newValue } }
    var playerLayer: AVPlayerLayer { return layer as! AVPlayerLayer }
    override static var layerClass: AnyClass { return AVPlayerLayer.self }
    override init(frame: CGRect) { 
        super.init(frame: frame)
        playerLayer.videoGravity = .resizeAspect
        backgroundColor = .black 
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - AVPlayer UIViewRepresentable
struct AVPlayerUIView: UIViewRepresentable {
    let player: AVPlayer?
    var videoGravity: AVLayerVideoGravity = .resizeAspect
    
    func makeUIView(context: Context) -> AVPlayerContainerView { 
        let v = AVPlayerContainerView()
        v.player = player
        v.playerLayer.videoGravity = videoGravity
        return v 
    }
    
    func updateUIView(_ uiView: AVPlayerContainerView, context: Context) { 
        uiView.player = player
        uiView.playerLayer.videoGravity = videoGravity
    }
}

// MARK: - VLC Player UIViewRepresentable
#if !targetEnvironment(simulator)
struct VLCPlayerUIView: UIViewRepresentable {
    let mediaPlayer: VLCMediaPlayer

    final class Coordinator {
        weak var mediaPlayer: VLCMediaPlayer?
        weak var attachedView: UIView?

        init(mediaPlayer: VLCMediaPlayer) {
            self.mediaPlayer = mediaPlayer
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(mediaPlayer: mediaPlayer)
    }
    
    func makeUIView(context: Context) -> UIView { 
        let v = UIView()
        v.backgroundColor = .black
        v.clipsToBounds = true
        v.layer.masksToBounds = true
        v.isOpaque = true
        context.coordinator.mediaPlayer = mediaPlayer
        setDrawable(for: mediaPlayer, view: v, coordinator: context.coordinator)
        return v 
    }
    
    func updateUIView(_ uiView: UIView, context: Context) { 
        uiView.backgroundColor = .black
        uiView.clipsToBounds = true
        uiView.layer.masksToBounds = true
        uiView.isOpaque = true
        context.coordinator.mediaPlayer = mediaPlayer
        setDrawable(for: mediaPlayer, view: uiView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if coordinator.attachedView === uiView {
            coordinator.attachedView = nil
        }
    }

    private func setDrawable(for mediaPlayer: VLCMediaPlayer, view: UIView, coordinator: Coordinator) {
        let attach = {
            if coordinator.attachedView !== view {
                mediaPlayer.drawable = view
                coordinator.attachedView = view
            }
        }
        if Thread.isMainThread {
            attach()
        } else {
            DispatchQueue.main.async(execute: attach)
        }
    }
}
#endif

// MARK: - Clock View
struct ClockView: View {
    @AppStorage("use24HourFormat") private var use24h = true
    @State private var currentTime = Date()
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    var body: some View {
        Text(timeString)
            .font(.system(size: 14, weight: .bold, design: .monospaced))
            .foregroundColor(.white)
            .onReceive(timer) { _ in currentTime = Date() }
    }
    
    var timeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = use24h ? "HH:mm" : "h:mm a"
        return formatter.string(from: currentTime)
    }
}

// MARK: - Loading View
struct LoadingView: View {
    @ObservedObject private var loc = LocalizationManager.shared
    var body: some View {
        ZStack {
            Color.black.opacity(0.5)
            VStack(spacing: 16) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.5)
                Text(loc.t("loading"))
                    .foregroundColor(.white)
                    .font(.subheadline)
            }
        }
    }
}

// MARK: - Async Image with Placeholder
struct StreamThumbnail: View {
    let url: String?
    let size: CGFloat
    
    var body: some View {
        if let urlString = url, let imageURL = URL(string: urlString) {
            AsyncImage(url: imageURL) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                case .failure:
                    placeholderView
                case .empty:
                    ProgressView()
                @unknown default:
                    placeholderView
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            placeholderView
                .frame(width: size, height: size)
        }
    }
    
    private var placeholderView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.3))
            Image(systemName: "tv")
                .foregroundColor(.gray)
        }
    }
}
