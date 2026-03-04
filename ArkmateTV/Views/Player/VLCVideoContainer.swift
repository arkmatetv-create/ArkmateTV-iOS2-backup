import SwiftUI
import UIKit
import MobileVLCKit

final class VLCVideoContainerView: UIView {
    weak var player: VLCMediaPlayer?
    var surface: iOSPlayerService.VideoSurface = .main
    private var lastLayoutBounds: CGRect = .zero

    override func layoutSubviews() {
        super.layoutSubviews()

        guard bounds.size != .zero else { return }
        guard bounds != lastLayoutBounds else { return }
        lastLayoutBounds = bounds

        guard player != nil else { return }

        // Fullscreen/rotation transitions can leave VLC bound to a stale drawable.
        // Force active surface rebind to this concrete UIView.
        iOSPlayerService.shared.rebindDrawableOnLayoutIfNeeded(for: self, surface: surface)
    }
}

struct VLCVideoContainer: UIViewRepresentable {
    let mediaPlayer: VLCMediaPlayer
    var shouldAttach: Bool = true
    var surface: iOSPlayerService.VideoSurface = .main
    var onAttach: (() -> Void)? = nil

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
        let view = VLCVideoContainerView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.layer.masksToBounds = true
        view.isOpaque = true
        view.isUserInteractionEnabled = false
        view.player = mediaPlayer
        view.surface = surface

        context.coordinator.mediaPlayer = mediaPlayer
        setDrawable(
            for: mediaPlayer,
            view: view,
            shouldAttach: shouldAttach,
            coordinator: context.coordinator,
            onAttach: onAttach
        )

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        uiView.backgroundColor = .black
        uiView.clipsToBounds = true
        uiView.layer.masksToBounds = true
        uiView.isOpaque = true
        if let container = uiView as? VLCVideoContainerView {
            container.player = mediaPlayer
            container.surface = surface
        }
        context.coordinator.mediaPlayer = mediaPlayer
        setDrawable(
            for: mediaPlayer,
            view: uiView,
            shouldAttach: shouldAttach,
            coordinator: context.coordinator,
            onAttach: onAttach
        )
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if coordinator.attachedView === uiView {
            iOSPlayerService.shared.detachViewIfNeeded(uiView)
            coordinator.attachedView = nil
        }
    }

    private func setDrawable(
        for mediaPlayer: VLCMediaPlayer,
        view: UIView,
        shouldAttach: Bool,
        coordinator: Coordinator,
        onAttach: (() -> Void)?
    ) {
        let work = {
            if shouldAttach {
                let didAttach = iOSPlayerService.shared.attachVideoView(view, surface: surface)
                if didAttach {
                    let wasAttachedToThisView = coordinator.attachedView === view
                    coordinator.attachedView = view
                    if !wasAttachedToThisView {
                        onAttach?()
                    }
                } else if coordinator.attachedView == nil {
                    // Keep inactive surfaces registered in service, do not detach.
                    // Detaching here causes stale drawable races during mini->fullscreen swaps.
                    coordinator.attachedView = view
                }
            } else if coordinator.attachedView === view {
                iOSPlayerService.shared.detachViewIfNeeded(view)
                coordinator.attachedView = nil
            }
        }

        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
