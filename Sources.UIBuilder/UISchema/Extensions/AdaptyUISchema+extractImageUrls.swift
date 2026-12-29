//
//  AdaptyUISchema+extractImageUrls.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 06.03.2024
//

import Foundation

extension AdaptyUISchema {
    func extractUrlAssets(
        forLocaleId localeId: LocaleId
    ) -> (
        imageUrls: Set<URL>,
        videoUrls: Set<URL>,
        dataAssets: Set<VC.DataAsset>
    ) {
        let assets: [String: Asset] =
            if let localAssets = localization(by: localeId)?.assets {
                localAssets.merging(self.assets, uniquingKeysWith: { current, _ in current })
            } else {
                self.assets
            }

        var imageUrls = Set<URL>()
        var videoUrls = Set<URL>()
        var dataAssets = Set<VC.DataAsset>()

        for case let .asset(asset) in assets.values {
            switch asset {
            case let .image(image):
                if let url = image.url { imageUrls.insert(url) }
            case let .video(video):
                videoUrls.insert(video.url)
                if let url = video.image.url { imageUrls.insert(url) }
            case let .data(data):
                if data.url != nil { dataAssets.insert(data) }
            default:
                break
            }
        }

        return (imageUrls, videoUrls, dataAssets)
    }
}
