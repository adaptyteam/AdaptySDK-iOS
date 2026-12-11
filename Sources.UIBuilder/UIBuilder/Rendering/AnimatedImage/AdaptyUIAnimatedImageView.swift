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

/// Plays the frames of an animated image according to `VC.Playback`:
/// - starts when the view is on screen, restarts from the first frame on every new appearance;
/// - holds the first frame for `startDelay`, plays `loopCount` loops (forever when `.infinite`)
///   with `loopDelay` on the last frame between loops, and stops on the last frame;
/// - pauses in background (iOS) and resumes from the same frame;
/// - with `tint`, fills the opaque part of every frame with the tint color.
final class AdaptyUIAnimatedImagePlayerView: AnimatedImageView {
    private var playback: VC.Playback?
    private var tint: UIColor?
    private let tintMaskLayer = CALayer()
    private var contentsObservation: NSKeyValueObservation?
    private var isDisplaying = false

    private(set) var isOnScreen = false
    private var pendingStart: DispatchWorkItem?

    func configure(image: UIImage, tint: UIColor?, playback: VC.Playback) {
        autoPlayAnimatedImage = false
        contentMode = .scaleToFill
        isUserInteractionEnabled = false
        #if os(iOS)
        purgeFramesOnBackground = true
        #endif

        let playbackChanged = self.playback != playback
        // The assets cache decodes the file again for another color scheme: the same bytes are the same animation.
        let sameFile = self.image?.kf.animatedImageData.map { $0 == image.kf.animatedImageData } ?? false
        let imageChanged = self.image !== image && !sameFile
        self.playback = playback
        repeatCount = playback.loopCount
        loopDelay = playback.loopDelay
        applyTint(tint)

        if imageChanged { self.image = image }
        if imageChanged || playbackChanged, isOnScreen { restart() }
    }

    // MARK: Appearance

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            VisibilityPoller.shared.remove(self)
            setOnScreen(false)
        } else {
            VisibilityPoller.shared.add(self)
            checkVisibility()
        }
    }

    fileprivate func checkVisibility() {
        setOnScreen(computeIsOnScreen())
    }

    private func computeIsOnScreen() -> Bool {
        guard let window, bounds.width > 0, bounds.height > 0 else { return false }
        // A hidden or transparent ancestor hides the view too; SwiftUI `.opacity` lands on an ancestor layer.
        var opacity: Float = 1
        var current: CALayer? = layer
        while let layer = current, layer !== window.layer {
            if layer.isHidden { return false }
            opacity *= layer.opacity
            current = layer.superlayer
        }
        guard opacity > 0.01 else { return false }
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
            // UIImageView writes its image into `layer.contents` by itself (a trait change, a new image), bypassing
            // `display`, and the frame would be drawn over the tint color; display the current frame again instead.
            contentsObservation = contentsObservation ?? layer.observe(\.contents) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    guard let self, self.tint != nil, !self.isDisplaying, self.layer.contents != nil else { return }
                    self.display(self.layer)
                }
            }
            backgroundColor = tint
            tintMaskLayer.contentsGravity = .resize
            tintMaskLayer.frame = bounds
            layer.mask = tintMaskLayer
        } else {
            contentsObservation = nil
            backgroundColor = nil
            layer.mask = nil
        }
        layer.setNeedsDisplay()
    }

    override func display(_ layer: CALayer) {
        isDisplaying = true
        defer { isDisplaying = false }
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

/// One visibility check, 8 times a second, for every player view in a window. Scrolling and SwiftUI
/// opacity give a view no callback, so it is polled; the link runs only while some view is in a window.
// ponytail: polls while a finished animation stays on screen; callbacks from the scroll view if that matters.
@MainActor
final class VisibilityPoller: NSObject {
    static let shared = VisibilityPoller()

    private let views = NSHashTable<AdaptyUIAnimatedImagePlayerView>.weakObjects()
    private var link: CADisplayLink?

    var isPolling: Bool { link != nil }

    func add(_ view: AdaptyUIAnimatedImagePlayerView) {
        views.add(view)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFramesPerSecond = 8
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func remove(_ view: AdaptyUIAnimatedImagePlayerView) {
        views.remove(view)
        stopIfIdle()
    }

    @objc private func tick() {
        views.allObjects.forEach { $0.checkVisibility() }
        stopIfIdle()
    }

    private func stopIfIdle() {
        guard views.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
    }
}

struct AdaptyUIAnimatedImageRepresentable: UIViewRepresentable {
    let image: UIImage
    let tint: Color?
    let playback: VC.Playback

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
    var playback: VC.Playback?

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
