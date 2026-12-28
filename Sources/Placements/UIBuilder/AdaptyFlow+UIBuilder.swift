//
//  AdaptyFlow+UIBuilder.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import AdaptyUIBuilder
import Foundation

extension AdaptyFlow {
    func asUIBuilderFlow() -> VC.FlowInfo {
        .init(
            placementId: placement.id,
            variationId: variationId,
            variationName: variationName,
            abTestName: placement.abTestName,
            name: name,
            products: paywalls.flatMap { $0.asUIBuilderFlowProducts() }
        )
    }
}

private extension AdaptyFlowPaywall {
    func asUIBuilderFlowProducts() -> [VC.FlowInfo.ProductInfo] {
        products.compactMap { product in
            guard let flowProductId = product.flowProductId else { return nil }

            return VC.FlowInfo.ProductInfo(
                flowProductId: flowProductId,
                adaptyProductId: product.adaptyProductId,
                adaptyAccessLevelId: product.productInfo.accessLevelId,
                adaptyProductType: product.productInfo.period.rawValue,
                paywallVariationId: variationId,
                paywallName: name
            )
        }
    }
}
