import SwiftUI
import AVKit

private final class AVPlayerLayerContainerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        guard let layer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer.")
        }
        return layer
    }

    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }
}

private struct AVVideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> AVPlayerLayerContainerView {
        let view = AVPlayerLayerContainerView()
        view.player = player
        return view
    }

    func updateUIView(_ uiView: AVPlayerLayerContainerView, context: Context) {
        if uiView.player !== player {
            uiView.player = player
        }
        uiView.playerLayer.frame = uiView.bounds
    }

    static func dismantleUIView(_ uiView: AVPlayerLayerContainerView, coordinator: ()) {
        uiView.player = nil
    }
}

struct HybridVideoView: View {
    @ObservedObject var service: HybridPlayerService

    var body: some View {
        ZStack {
            switch service.activeEngine {
            case .avplayer:
                AVVideoSurface(player: service.avPlayer)
                    .transition(.opacity)
            case .vlc:
                VLCVideoContainer(
                    mediaPlayer: service.vlcService.mediaPlayer,
                    shouldAttach: true,
                    surface: .main
                )
                .transition(.opacity)
            }
        }
        .background(Color.black)
        .clipped()
        .animation(.easeInOut(duration: 0.2), value: service.activeEngine)
    }
}
