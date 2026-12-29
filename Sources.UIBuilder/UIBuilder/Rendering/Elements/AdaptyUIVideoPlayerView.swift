//
//  SwiftUIView.swift
//
//
//  Created by Aleksey Goncharov on 25.07.2024.
//

#if canImport(UIKit)

import AVKit
import SwiftUI

extension VC.AspectRatio {
    var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fit: .resizeAspect
        case .fill: .resizeAspectFill
        case .stretch: .resize
        }
    }

    var swiftUIContentMode: SwiftUI.ContentMode {
        switch self {
        case .fit: .fit
        case .fill, .stretch: .fill
        }
    }
}

extension View {
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    @ViewBuilder
    func applyAspectLayout(ratio: Double?, aspect: VC.AspectRatio) -> some View {
        switch (ratio, aspect) {
        case (nil, _):
            frame(maxWidth: .infinity, maxHeight: .infinity)
        case let (ratio?, .fit):
            aspectRatio(ratio, contentMode: .fit)
        case let (ratio?, .fill), let (ratio?, .stretch):
            AdaptyUIAspectFillLayout {
                aspectRatio(ratio, contentMode: .fill)
            }
        }
    }
}

/// The frame of a video or an image that fills: the proposal itself where both
/// lengths are proposed, so the content crops instead of growing past its slot. On an axis
/// without a proposal the video keeps the length its aspect ratio gives it, which
/// is what a hugging parent sizes itself by.
///
/// The content that covers the bounds sits at `anchor` of them: a video in the
/// centre, as `AVPlayerLayer` places it, an image centred horizontally and from
/// the top.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIAspectFillLayout: Layout {
    var anchor: UnitPoint = .center

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        if let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite {
            return CGSize(width: width, height: height)
        }
        return subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(
            at: CGPoint(
                x: bounds.minX + anchor.x * bounds.width,
                y: bounds.minY + anchor.y * bounds.height
            ),
            anchor: anchor,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

private extension View {
    /// Lays out resizable image content the way `AVPlayerLayer` lays out video
    /// with the matching gravity: centered in the bounds. Without a bounded
    /// proposal it falls back to the content's own size.
    @ViewBuilder
    func videoGravityLayout(_ aspect: VC.AspectRatio) -> some View {
        switch aspect {
        case .fit, .fill:
            aspectRatio(contentMode: aspect.swiftUIContentMode)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        case .stretch:
            frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
    }
}

/// The video's preview image, laid out like the video it stands in for, so the
/// first frame replaces it in place.
private struct AdaptyUIVideoPlaceholderView: View {
    let asset: AdaptyUIResolvedImageAsset
    let aspect: VC.AspectRatio

    var body: some View {
        switch asset {
        case .image(let image):
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .videoGravityLayout(aspect)
            }
        case .remote(let url, let preview):
            RemoteImage(
                url: url,
                placeholder: {
                    if let preview {
                        Image(uiImage: preview)
                            .resizable()
                            .videoGravityLayout(aspect)
                    }
                }
            )
            .resizable()
            .videoGravityLayout(aspect)
        }
    }
}

/// An empty view over the video that tells the player when to play: from the first time half of
/// the video can be seen until the view goes away. A video scrolled off the screen, or on a pager page that is
/// not shown, plays on; it pauses while the view is out of its window.
final class AdaptyUIVideoVisibilityView: UIView, VisibilityPolledView {
    private let manager: AdaptyUIVideoPlayerManager
    private var hasAppeared = false

    init(manager: AdaptyUIVideoPlayerManager) {
        self.manager = manager
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            VisibilityPoller.shared.remove(self)
            manager.setActive(false, view: ObjectIdentifier(self))
        } else if hasAppeared {
            manager.setActive(true, view: ObjectIdentifier(self))
        } else {
            VisibilityPoller.shared.add(self)
            checkVisibility()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        checkVisibility()
    }

    func checkVisibility() {
        guard !hasAppeared, computeIsMostlyOnScreen() else { return }
        hasAppeared = true
        VisibilityPoller.shared.remove(self)
        manager.setActive(true, view: ObjectIdentifier(self))
    }

    func detach() {
        removeFromSuperview()
        manager.forget(view: ObjectIdentifier(self))
    }
}

struct AdaptyUIVideoPlayerView: UIViewControllerRepresentable {
    var player: AVPlayer
    var manager: AdaptyUIVideoPlayerManager
    var videoGravity: AVLayerVideoGravity

    func makeCoordinator() -> AdaptyUIVideoVisibilityView {
        AdaptyUIVideoVisibilityView(manager: manager)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let playerViewController = AVPlayerViewController()
        playerViewController.view.backgroundColor = .clear

        playerViewController.showsPlaybackControls = false
        playerViewController.updatesNowPlayingInfoCenter = false
        playerViewController.requiresLinearPlayback = true
        playerViewController.player = player
        playerViewController.videoGravity = videoGravity
        playerViewController.allowsPictureInPicturePlayback = false

        let visibilityView = context.coordinator
        if let container = playerViewController.contentOverlayView {
            visibilityView.frame = container.bounds
            container.addSubview(visibilityView)
        }

        return playerViewController
    }

    func updateUIViewController(_: AVPlayerViewController, context _: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: AdaptyUIVideoVisibilityView) {
        coordinator.detach()
        uiViewController.player = nil
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIVideoView: View {
    @EnvironmentObject
    private var stateViewModel: AdaptyUIStateViewModel
    @EnvironmentObject
    private var viewModel: AdaptyUIAssetsViewModel
    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance

    @EnvironmentObject
    private var navigatorViewModel: AdaptyUINavigatorViewModel
    @Environment(\.adaptyScreenInstanceId)
    private var screenInstanceId: String?

    private let video: VC.VideoPlayer
    private let elementIndex: VC.ElementIndex

    init(video: VC.VideoPlayer, elementIndex: VC.ElementIndex) {
        self.video = video
        self.elementIndex = elementIndex
    }

    var body: some View {
        if let videoAsset = viewModel.resolvedAsset(
            video.asset,
            mode: colorScheme.toVCMode,
            screen: screen
        ).asVideoAsset {
            let playerKey = AdaptyUIAssetsViewModel.PlayerKey(
                navigatorId: navigatorViewModel.id,
                screenInstanceId: screenInstanceId,
                elementIndex: elementIndex,
                videoId: videoAsset.id,
                playback: video.playback
            )
            let playerManager = viewModel.getOrCreatePlayerManager(
                for: videoAsset,
                key: playerKey,
                onPlayToEnd: video.actions.isEmpty ? nil : { [weak stateViewModel] in
                    stateViewModel?.execute(actions: video.actions, screen: screen)
                }
            )

            // The placeholder stays under the player for the element's lifetime:
            // the player layer is transparent until its first frame is composited,
            // so the placeholder shows through without a gap, however late that is.
            ZStack {
                if let placeholder = videoAsset.image {
                    AdaptyUIVideoPlaceholderView(asset: placeholder, aspect: video.aspect)
                        .allowsHitTesting(false)
                }

                if let player = playerManager.player {
                    AdaptyUIVideoPlayerView(
                        player: player,
                        manager: playerManager,
                        videoGravity: video.aspect.videoGravity
                    )
                }
            }
            .applyAspectLayout(ratio: videoAsset.ratio, aspect: video.aspect)
            .clipped()
            .id(playerKey)
        } else {
            Rectangle()
        }
    }
}

#endif
