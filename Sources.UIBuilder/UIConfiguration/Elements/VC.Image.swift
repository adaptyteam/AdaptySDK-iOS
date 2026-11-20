//
//  VC.Image.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 25.03.2024
//

import Foundation

extension VC {
    struct Image: Sendable {
        let asset: AssetReference
        let aspect: AspectRatio
        let tint: AssetReference?
        /// Frame playback of an animated file. `nil` shows the first frame.
        let playback: Playback?
    }
}

extension VC.Image {
    /// Subset of `Animation.Timeline` for the frames of an animated image. `loop` is always `normal`
    /// for now: an unknown `loop` value from a newer format plays as `normal`.
    struct Playback: Sendable, Hashable {
        /// `nil` repeats forever.
        let loopCount: Int?
        let startDelay: TimeInterval
        let loopDelay: TimeInterval
    }
}
