//
//  AdaptyUIAnimatedImageView.swift
//  AdaptyUIBuilder
//
//  POC: frame playback of animated WebP and GIF on top of Kingfisher's AnimatedImageView.
//

#if canImport(UIKit)

import SwiftUI
import UIKit

extension UIImage {
    /// Decodes like `UIImage(data:scale:)`; GIF and animated WebP keep a frame source for playback.
    static func adaptyImage(data: Data, scale: CGFloat = 1) -> UIImage? {
        KingfisherWrapper.image(data: data, scale: scale)
    }

    var adaptyIsAnimated: Bool {
        (kf.imageFrameCount ?? 0) > 1 && kf.frameSource != nil
    }
}

/// Plays the frames of an animated image according to `VC.Image.Playback`:
/// - starts when the view is on screen, restarts from the first frame on every new appearance;
/// - holds the first frame for `startDelay`, plays `loopCount` loops (forever when `nil`)
///   with `loopDelay` on the last frame between loops, and stops on the last frame;
/// - pauses in background (iOS) and resumes from the same frame;
/// - with `tint`, fills the opaque part of every frame with the tint color.
final class AdaptyUIAnimatedImagePlayerView: AnimatedImageView {
    private var playback: VC.Image.Playback?
    private var tint: UIColor?
    private let tintMaskLayer = CALayer()

    private var visibilityLink: CADisplayLink?
    private(set) var isOnScreen = false
    private var pendingStart: DispatchWorkItem?

    func configure(image: UIImage, tint: UIColor?, playback: VC.Image.Playback) {
        autoPlayAnimatedImage = false
        contentMode = .scaleToFill
        isUserInteractionEnabled = false
        #if os(iOS)
        purgeFramesOnBackground = true
        #endif

        let playbackChanged = self.playback != playback
        let imageChanged = self.image !== image
        self.playback = playback
        repeatCount = playback.loopCount.map { .finite(count: UInt($0)) } ?? .infinite
        loopDelay = playback.loopDelay
        applyTint(tint)

        if imageChanged { self.image = image }
        if (imageChanged || playbackChanged), isOnScreen { restart() }
    }

    // MARK: Appearance

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            visibilityLink?.invalidate()
            visibilityLink = nil
            setOnScreen(false)
        } else if visibilityLink == nil {
            let link = CADisplayLink(target: VisibilityProxy(self), selector: #selector(VisibilityProxy.tick))
            link.preferredFramesPerSecond = 8
            link.add(to: .main, forMode: .common)
            visibilityLink = link
            checkVisibility()
        }
    }

    fileprivate func checkVisibility() {
        setOnScreen(computeIsOnScreen())
    }

    private func computeIsOnScreen() -> Bool {
        guard let window, !isHidden, alpha > 0.01, bounds.width > 0, bounds.height > 0 else { return false }
        let rect = convert(bounds, to: window).intersection(window.bounds)
        return !rect.isNull && rect.width > 0.5 && rect.height > 0.5
    }

    private func setOnScreen(_ value: Bool) {
        guard value != isOnScreen else { return }
        isOnScreen = value
        if value { restart() } else { stopPlayback() }
    }

    /// From the first frame, with the start delay and the full loop count.
    func restart() {
        stopPlayback()
        let current = image
        image = nil
        image = current
        guard let playback else { return }

        if playback.startDelay > 0 {
            let work = DispatchWorkItem { [weak self] in self?.startAnimating() }
            pendingStart = work
            DispatchQueue.main.asyncAfter(deadline: .now() + playback.startDelay, execute: work)
        } else {
            startAnimating()
        }
    }

    private func stopPlayback() {
        pendingStart?.cancel()
        pendingStart = nil
        stopAnimating()
    }

    // MARK: Tint

    private func applyTint(_ tint: UIColor?) {
        guard self.tint != tint else { return }
        self.tint = tint
        if let tint {
            backgroundColor = tint
            tintMaskLayer.contentsGravity = .resize
            tintMaskLayer.frame = bounds
            layer.mask = tintMaskLayer
        } else {
            backgroundColor = nil
            layer.mask = nil
        }
        layer.setNeedsDisplay()
    }

    override func display(_ layer: CALayer) {
        super.display(layer)
        guard tint != nil else { return }
        // The frame becomes the alpha mask of the tint color.
        tintMaskLayer.contents = layer.contents
        tintMaskLayer.contentsScale = layer.contentsScale
        layer.contents = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintMaskLayer.frame = bounds
        CATransaction.commit()
    }
}

/// CADisplayLink retains its target; this breaks the cycle.
private final class VisibilityProxy: NSObject {
    weak var view: AdaptyUIAnimatedImagePlayerView?
    init(_ view: AdaptyUIAnimatedImagePlayerView) { self.view = view }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let view else {
            link.invalidate()
            return
        }
        view.checkVisibility()
    }
}

struct AdaptyUIAnimatedImageRepresentable: UIViewRepresentable {
    let image: UIImage
    let tint: Color?
    let playback: VC.Image.Playback

    func makeUIView(context _: Context) -> AdaptyUIAnimatedImagePlayerView {
        let view = AdaptyUIAnimatedImagePlayerView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.configure(image: image, tint: tint.map { UIColor($0) }, playback: playback)
        return view
    }

    func updateUIView(_ view: AdaptyUIAnimatedImagePlayerView, context _: Context) {
        view.configure(image: image, tint: tint.map { UIColor($0) }, playback: playback)
    }
}

/// Drop-in replacement for `Image(uiImage:).resizable()`.
///
/// Frames play only with `playback` and only for an animated file; otherwise the first frame is shown.
/// Layout is always driven by the static first frame, so `aspectRatio`, `frame` and friends behave exactly
/// as before; the animation is overlaid on top of it with the same frame.
struct AdaptyUIResizableImage: View {
    let uiImage: UIImage
    var tint: Color?
    var playback: VC.Image.Playback?

    var body: some View {
        if let playback, uiImage.adaptyIsAnimated {
            Image(uiImage: uiImage)
                .resizable()
                .hidden()
                .overlay(AdaptyUIAnimatedImageRepresentable(image: uiImage, tint: tint, playback: playback))
        } else if let tint {
            Image(uiImage: uiImage)
                .resizable()
                .renderingMode(.template)
                .foregroundColor(tint)
        } else {
            Image(uiImage: uiImage)
                .resizable()
        }
    }
}

#endif
