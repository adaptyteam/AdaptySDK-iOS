//
//  AdaptyFlow.LayoutVariant+Cache.swift
//  Adapty
//
//  Created by Aleksei Valiano on 12.06.2026.
//

import AdaptyUIBuilder
import Foundation

extension AdaptyFlow.LayoutVariant {
    var cacheKey: Cache.ItemKey {
        .init(
            scope: .shared,
            itemType: .flowLayout,
            itemId: id
        )
    }
}
