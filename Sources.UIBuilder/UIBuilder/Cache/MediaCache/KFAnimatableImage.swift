//
//  KFAnimatableImage.swift
//  AdaptyUIBuilder
//
//  POC: animated WebP (and GIF) support.
//

#if canImport(UIKit)

import SwiftUI
import UIKit

/// `KFImage` counterpart that renders through `AdaptyUIResizableImage`, so an animated file plays
/// by `VC.Playback` instead of showing its first frame. Always resizable.
struct KFAnimatableImage: KFImageProtocol {
    var context: KFImage.Context<AdaptyUIKFAnimatableHolder>

    init(context: KFImage.Context<AdaptyUIKFAnimatableHolder>) {
        self.context = context
    }
}

struct AdaptyUIKFAnimatableHolder: KFImageHoldingView, Sendable {
    typealias RenderingView = AdaptyUIResizableImage

    let image: UIImage
    var tint: Color?
    var playback: VC.Playback?

    var body: some View {
        AdaptyUIResizableImage(uiImage: image, tint: tint, playback: playback)
    }

    func with(tint: Color?, playback: VC.Playback?) -> Self {
        var copy = self
        copy.tint = tint
        copy.playback = playback
        return copy
    }

    static func created(from image: UIImage?, context _: KFImage.Context<Self>) -> Self {
        .init(image: image ?? UIImage())
    }
}

#endif
