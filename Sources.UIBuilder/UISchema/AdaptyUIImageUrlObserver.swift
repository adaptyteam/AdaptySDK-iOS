//
//  AdaptyUIImageUrlObserver.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 03.04.2024
//

import Foundation

#if !Dev

package protocol AdaptyUIPreloadAssetObserver: Sendable {
    func extractedImageUrls(_: Set<URL>)
    func extractedVideoUrls(_: Set<URL>)
    func extractedDataAssets(_: Set<AdaptyUIConfiguration.DataAsset>)
}

#else

public protocol AdaptyUIPreloadAssetObserver: Sendable {
    func extractedImageUrls(_: Set<URL>)
    func extractedVideoUrls(_: Set<URL>)
    func extractedDataAssets(_: Set<AdaptyUIConfiguration.DataAsset>)
}

extension AdaptyUIBuilderDev {
    public nonisolated static func setPreloadAssetObserver(_ observer: AdaptyUIPreloadAssetObserver) {
        AdaptyUIBuilder.setPreloadAssetObserver(observer)
    }

    public nonisolated static func sendPreloadAssetsToObserver(_ schema: AdaptyUISchema, forLocaleId localeId: LocaleId) {
        AdaptyUIBuilder.sendPreloadAssetsToObserver(schema, forLocaleId: localeId)
    }
}

#endif

extension AdaptyUIBuilder {
    /// A lock, not an actor: once `setPreloadAssetObserver` returns, the next send must see the observer.
    private final class Holder: @unchecked Sendable {
        private let lock = NSLock()
        private var observer: AdaptyUIPreloadAssetObserver?

        var preloadAssetObserver: AdaptyUIPreloadAssetObserver? {
            get { lock.withLock { observer } }
            set { lock.withLock { observer = newValue } }
        }
    }

    private static let holder = Holder()

    package nonisolated static func setPreloadAssetObserver(_ observer: AdaptyUIPreloadAssetObserver) {
        holder.preloadAssetObserver = observer
    }

    package nonisolated static func sendPreloadAssetsToObserver(_ schema: AdaptyUISchema, forLocaleId localeId: LocaleId) {
        guard let observer = holder.preloadAssetObserver else { return }

        Task {
            let (imageUrls, videoUrls, dataAssets) = schema.extractUrlAssets(forLocaleId: localeId)

            if imageUrls.isNotEmpty { observer.extractedImageUrls(imageUrls) }
            if videoUrls.isNotEmpty { observer.extractedVideoUrls(videoUrls) }
            if dataAssets.isNotEmpty { observer.extractedDataAssets(dataAssets) }
        }
    }
}
