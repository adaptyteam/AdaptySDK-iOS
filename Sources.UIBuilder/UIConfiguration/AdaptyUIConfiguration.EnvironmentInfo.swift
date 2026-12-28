//
//  AdaptyUIConfiguration.EnvironmentInfo.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//
import Foundation

public extension AdaptyUIConfiguration {

    struct EnvironmentInfo: Sendable {
        let values: [String: any Sendable]
        let products: [FlowInfo.ProductInfo]

        public init(
            sdkVersion: String,
            osName: String,
            osVersion: String,
            deviceModel: String,
            appBundleId: String?,
            appVersion: String?,
            appBuild: String?,
            appCurrentLocale: String?,
            userLocales: [String],
            userUses24HourClock: Bool,
            flow: FlowInfo
        ) {
            let properties: [String: (any Sendable)?] = [
                "sdkVersion": sdkVersion,
                "osName": osName,
                "osVersion": osVersion,
                "deviceModel": deviceModel,
                "appBundleId": appBundleId,
                "appVersion": appVersion,
                "appBuild": appBuild,
                "appCurrentLocale": appCurrentLocale,
                "userLocales": userLocales,
                "userUses24HourClock": userUses24HourClock,
            ]

            values = properties.compactMapValues { $0 }
                .merging(flow.values) { _, new in new }

            products = flow.products
        }

        public init(
            sdkVersion: String,
            osName: String,
            osVersion: String,
            deviceModel: String,
            appBundleId: String?,
            appVersion: String?,
            appBuild: String?,
            appCurrentLocale: String?,
            userLocales: [String],
            userUses24HourClock: Bool,
            placementId: String,
            variationId: String,
            variationName: String?,
            abTestName: String,
            name: String,
            products: [FlowInfo.ProductInfo]
        ) {
            self.init(
                sdkVersion: sdkVersion,
                osName: osName,
                osVersion: osVersion,
                deviceModel: deviceModel,
                appBundleId: appBundleId,
                appVersion: appVersion,
                appBuild: appBuild,
                appCurrentLocale: appCurrentLocale,
                userLocales: userLocales,
                userUses24HourClock: userUses24HourClock,
                flow: .init(
                    placementId: placementId,
                    variationId: variationId,
                    variationName: variationName,
                    abTestName: abTestName,
                    name: name,
                    products: products
                )
            )
        }
    }

    struct FlowInfo: Sendable {
        let values: [String: any Sendable]
        let products: [ProductInfo]

        public init(
            placementId: String,
            variationId: String,
            variationName: String?,
            abTestName: String,
            name: String,
            products: [ProductInfo]
        ) {
            let properties: [String: (any Sendable)?] = [
                "placementId": placementId,
                "placementVariationId": variationId,
                "placementVariationName": variationName,
                "placementABTestName": abTestName,
                "placementName": name
            ]
            values = properties.compactMapValues { $0 }
            self.products = products
        }
    }
}

public extension AdaptyUIConfiguration.FlowInfo {
    struct ProductInfo: Sendable {
        let values: [String: any Sendable]
        let id: String

        public init(
            flowProductId: String,
            adaptyProductId: String,
            adaptyAccessLevelId: String,
            adaptyProductType: String,
            paywallVariationId: String,
            paywallName: String
        ) {
            id = flowProductId
            let properties: [String: (any Sendable)?] = [
                "flowProductId": flowProductId,
                "adaptyProductId": adaptyProductId,
                "adaptyAccessLevelId": adaptyAccessLevelId,
                "adaptyProductType": adaptyProductType,
                "paywallVariationId": paywallVariationId,
                "paywallName": paywallName
            ]
            values = properties.compactMapValues { $0 }
        }

        public init(
            flowProductId: String,
            adaptyProductId: String,
            adaptyAccessLevelId: String,
            adaptyProductType: String,
            paywallVariationId: String,
            paywallName: String,

            localizedDescription: String,
            localizedTitle: String,
            isFamilyShareable: Bool,
            regionCode: String?,
            price: PriceInfo,
            subscription: SubscriptionInfo?
        ) {
            id = flowProductId
            let properties: [String: (any Sendable)?] = [
                "flowProductId": flowProductId,
                "adaptyProductId": adaptyProductId,
                "adaptyAccessLevelId": adaptyAccessLevelId,
                "adaptyProductType": adaptyProductType,
                "paywallVariationId": paywallVariationId,
                "paywallName": paywallName,
                // vendors
                "localizedDescription": localizedDescription,
                "localizedTitle": localizedTitle,
                "isFamilyShareable": isFamilyShareable,
                "regionCode": regionCode,
                "price": price.values,
                "subscription": subscription?.values
            ]
            values = properties.compactMapValues { $0 }
        }
    }

    struct PriceInfo: Sendable {
        let values: [String: any Sendable]

        package init(
            amount: Double,
            priceFormatStyle: Decimal.FormatStyle.Currency,
            localizedString: String
        ) {
            self.init(
                amount: amount,
                currencyCode: priceFormatStyle.currencyCode,
                currencySymbol: priceFormatStyle.locale.currencySymbol,
                localizedString: localizedString
            )
        }

        public init(
            amount: Double,
            currencyCode: String,
            currencySymbol: String?,
            localizedString: String
        ) {
            let properties: [String: (any Sendable)?] = [
                "amount": amount,
                "currencyCode": currencyCode,
                "currencySymbol": currencySymbol,
                "localizedString": localizedString
            ]
            values = properties.compactMapValues { $0 }
        }
    }

    struct SubscriptionInfo: Sendable {
        let values: [String: any Sendable]

        public init(
            groupIdentifier: String,
            period: PeriodInfo,
            localizedPeriod: String?,
            pricingTerms: PricingTermsInfo,
            offer: OfferInfo?
        ) {
            let properties: [String: (any Sendable)?] = [
                "groupIdentifier": groupIdentifier,
                "period": period.values,
                "localizedPeriod": localizedPeriod,
                "pricingTerms": pricingTerms.values,
                "offer": offer?.values
            ]
            values = properties.compactMapValues { $0 }
        }
    }

}

public extension AdaptyUIConfiguration.FlowInfo.SubscriptionInfo {
    struct PricingTermsInfo: Sendable {
        let values: [String: any Sendable]

        public init(
            billingPlanId: String,
            billingPrice: AdaptyUIConfiguration.FlowInfo.PriceInfo,
            billingPeriod: PeriodInfo,
            commitmentInfo: CommitmentInfo
        ) {
            let properties: [String: (any Sendable)?] = [
                "billingPlanId": billingPlanId,
                "billingPrice": billingPrice.values,
                "billingPeriod": billingPeriod.values,
                "commitmentInfo": commitmentInfo.values
            ]
            values = properties.compactMapValues { $0 }
        }
    }

    struct CommitmentInfo: Sendable {
        let values: [String: any Sendable]

        public init(
            price: AdaptyUIConfiguration.FlowInfo.PriceInfo,
            period: PeriodInfo
        ) {
            let properties: [String: (any Sendable)?] = [
                "price": price.values,
                "period": period.values
            ]
            values = properties.compactMapValues { $0 }
        }
    }

    struct PeriodInfo: Sendable {
        let values: [String: any Sendable]

        public init(
            unit: String,
            numberOfUnits: Int
        ) {
            let properties: [String: (any Sendable)?] = [
                "unit": unit,
                "numberOfUnits": numberOfUnits
            ]
            values = properties.compactMapValues { $0 }
        }
    }

    struct OfferInfo: Sendable {
        let values: [String: any Sendable]

        public init(
            id: String?,
            type: String,
            price: AdaptyUIConfiguration.FlowInfo.PriceInfo?,
            paymentMode: String,
            period: PeriodInfo,
            numberOfPeriods: Int,
            localizedPeriod: String?,
            localizedNumberOfPeriods: String?
        ) {
            let phase: [String: (any Sendable)?] = [
                "price": price?.values,
                "paymentMode": paymentMode,
                "period": period.values,
                "numberOfPeriods": numberOfPeriods,
                "localizedPeriod": localizedPeriod,
                "localizedNumberOfPeriods": localizedNumberOfPeriods
            ]
            let properties: [String: (any Sendable)?] = [
                "id": id,
                "type": type,
                "phases": [phase.compactMapValues { $0 }]
            ]
            values = properties.compactMapValues { $0 }
        }
    }
}
