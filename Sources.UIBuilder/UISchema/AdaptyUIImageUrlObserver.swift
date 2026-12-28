//
//  AdaptyUIImageUrlObserver.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 03.04.2024
//

import Foundation

#if !Dev

package protocol AdaptyUIImageUrlObserver: Sendable {
    func extractedImageUrls(_: Set<URL>)
    // TODO: 5.3
    func extractedDataAssets(_: [AdaptyUIRemoteDataAsset])

}

#else

public protocol AdaptyUIImageUrlObserver: Sendable {
    func extractedImageUrls(_: Set<URL>)
    // TODO: 5.3
//    func extractedDataAssets(_: [AdaptyUIRemoteDataAsset])
}

extension AdaptyUIBuilderDev {
    public nonisolated static func setImageUrlObserver(_ observer: AdaptyUIImageUrlObserver) {
        AdaptyUIBuilder.setImageUrlObserver(observer)
    }

    public nonisolated static func sendImageUrlsToObserver(_ schema: AdaptyUISchema, forLocaleId localeId: LocaleId) {
        AdaptyUIBuilder.sendImageUrlsToObserver(schema, forLocaleId: localeId)
    }
}

#endif

extension AdaptyUIBuilder {
    private actor Holder {
        private(set) var imageUrlObserver: AdaptyUIImageUrlObserver?

        func set(imageUrlObserver observer: AdaptyUIImageUrlObserver) {
            imageUrlObserver = observer
        }
    }

    private static let holder = Holder()

    package nonisolated static func setImageUrlObserver(_ observer: AdaptyUIImageUrlObserver) {
        Task {
            await holder.set(imageUrlObserver: observer)
        }
    }

    package nonisolated static func sendImageUrlsToObserver(_ schema: AdaptyUISchema, forLocaleId localeId: LocaleId) {
        Task {
            guard let observer = await holder.imageUrlObserver else { return }
            let urls = schema.extractImageUrls(forLocaleId: localeId)
//            guard urls.isNotEmpty else { return }
//            observer.extractedImageUrls(urls)
// TODO: 5.3
            if urls.isNotEmpty { observer.extractedImageUrls(urls) }
            #if !Dev
            let dataAssets = schema.extractRemoteDataAssets(forLocalId: localeId)
            if !dataAssets.isEmpty { observer.extractedDataAssets(dataAssets) }
            #endif
        }
    }
}
