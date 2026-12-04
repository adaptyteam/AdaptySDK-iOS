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
        let playback: Playback?
    }
}

extension VC.Image {
    @inline(__always) var animated: Bool { playback != nil }
}
