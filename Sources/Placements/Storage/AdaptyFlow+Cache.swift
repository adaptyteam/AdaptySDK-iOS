//
//  AdaptyFlow+Cache.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 19.05.2026.
//

import Foundation

extension AdaptyFlow {
    static func cacheKey(variationId: String) -> Cache.ItemKey {
        .init(
            scope: .shared,
            itemType: .flow,
            itemId: variationId
        )
    }

    static func cacheKey(placementId: String, for audienceCriteria: AdaptyPlacement.AudienceCriteria?) -> Cache.ItemKey {
        .init(
            scope: .init(audienceCriteria),
            itemType: .flowVariants,
            itemId: placementId
        )
    }

    static func shouldUseNew(new: Cache.Meta, existing: Cache.Meta) -> Bool {
        existing.dataVersion <= new.dataVersion
    }

    static func shouldUseExisting(with fetchPolicy: AdaptyPlacementFetchPolicy, locale _: AdaptyLocale?) -> (@Sendable (Cache.Meta) -> Bool) {
        fetchPolicy.canReturnCache
    }
}
