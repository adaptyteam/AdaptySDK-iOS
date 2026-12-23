//
//  Dev_MockProduct.swift
//  AdaptyDeveloperTools
//

#if canImport(UIKit)

import Adapty
import AdaptyUIBuilder
import Foundation

struct Dev_MockProduct: ProductResolver, Sendable {
    let flowId: String
    let adaptyProductId: String
    let billingPlan: BillingPlanId?
    let paymentMode: PaymentModeId?
    let title: String?
    let description: String?
    let price: String?
    let priceAmount: String?
    let priceAmountInteger: String?
    let priceAmountFraction: String?
    let billingPrice: String?
    let billingPriceAmount: String?
    let billingPriceAmountInteger: String?
    let billingPriceAmountFraction: String?
    let currencyCode: String?
    let currencySymbol: String?
    let pricePerDay: String?
    let pricePerWeek: String?
    let pricePerMonth: String?
    let pricePerYear: String?
    let subscriptionPeriod: String?
    let billingPeriod: String?
    let offerPrice: String?
    let offerPeriods: String?
    let offerNumberOfPeriods: String?
    let offerPricePerDay: String?
    let offerPricePerWeek: String?
    let offerPricePerMonth: String?
    let offerPricePerYear: String?

    func value(byTag tag: TextProductTag) -> TextTagValue? {
        let raw: String? = switch tag {
        case .title: title
        case .description: description
        case .price: price
        case .priceAmount: priceAmount
        case .priceAmountInteger: priceAmountInteger
        case .priceAmountFraction: priceAmountFraction
        case .billingPrice: billingPrice
        case .billingPriceAmount: billingPriceAmount
        case .billingPriceAmountInteger: billingPriceAmountInteger
        case .billingPriceAmountFraction: billingPriceAmountFraction
        case .currencyCode: currencyCode
        case .currencySymbol: currencySymbol
        case .pricePerDay: pricePerDay
        case .pricePerWeek: pricePerWeek
        case .pricePerMonth: pricePerMonth
        case .pricePerYear: pricePerYear
        case .subscriptionPeriod: subscriptionPeriod
        case .subscriptionBillingPeriod: billingPeriod
        case .offerPrice: offerPrice
        case .offerPeriods: offerPeriods
        case .offerNumberOfPeriods: offerNumberOfPeriods
        case .offerPricePerDay: offerPricePerDay
        case .offerPricePerWeek: offerPricePerWeek
        case .offerPricePerMonth: offerPricePerMonth
        case .offerPricePerYear: offerPricePerYear
        }
        return raw.map(TextTagValue.value) ?? .notApplicable
    }
}

extension Dev_MockProduct {
    init(from preview: Dev_PreviewProduct) {
        let priceString = preview.price?.localizedString
        let currencyCode = preview.price?.currencyCode

        flowId = preview.flowProductId
        adaptyProductId = preview.adaptyProductId
        billingPlan = preview.subscription.map { $0.pricingTerms?.billingPlanId ?? "up_front" }
        paymentMode = preview.subscription?.offer?.paymentMode

        title = preview.localizedTitle
        description = preview.localizedDescription
        price = priceString
        (priceAmount, priceAmountInteger, priceAmountFraction) = Dev_MockProduct.amountParts(preview.price?.amount)

        let pricingTerms = preview.subscription?.pricingTerms
        billingPrice = pricingTerms?.billingPrice.localizedString ?? priceString
        (billingPriceAmount, billingPriceAmountInteger, billingPriceAmountFraction) =
            Dev_MockProduct.amountParts(pricingTerms?.billingPrice.amount ?? preview.price?.amount)

        self.currencyCode = currencyCode
        currencySymbol = preview.price?.currencySymbol

        let subscription = preview.subscription
        pricePerDay = Dev_MockProduct.pricePer(.day, preview: preview)
        pricePerWeek = Dev_MockProduct.pricePer(.week, preview: preview)
        pricePerMonth = Dev_MockProduct.pricePer(.month, preview: preview)
        pricePerYear = Dev_MockProduct.pricePer(.year, preview: preview)

        subscriptionPeriod = subscription?.localizedPeriod
        billingPeriod = pricingTerms.map { $0.localizedBillingPeriod } ?? subscriptionPeriod

        let offer = subscription?.offer
        offerPrice = offer?.price?.localizedString
        offerPeriods = offer?.localizedPeriod
        offerNumberOfPeriods = offer?.localizedNumberOfPeriods

        offerPricePerDay = Dev_MockProduct.offerPricePer(.day, preview: preview)
        offerPricePerWeek = Dev_MockProduct.offerPricePer(.week, preview: preview)
        offerPricePerMonth = Dev_MockProduct.offerPricePer(.month, preview: preview)
        offerPricePerYear = Dev_MockProduct.offerPricePer(.year, preview: preview)
    }

    private static func amountParts(_ amount: Double?) -> (String?, String?, String?) {
        guard let amount else { return (nil, nil, nil) }
        let fractionPart = Int((amount - floor(amount)) * 100 + 0.5)
        return (String(format: "%.2f", amount), String(Int(amount)), String(format: "%02d", fractionPart))
    }

    // MARK: - Price-per-period math: the SDK's, so the preview shows what the device does

    private static func period(_ period: Dev_PreviewProduct.Subscription.Period) -> AdaptySubscriptionPeriod {
        let unit: AdaptySubscriptionPeriod.Unit =
            switch period.unit {
            case "day": .day
            case "week": .week
            case "month": .month
            case "year": .year
            default: .unknown
            }
        // Normalized as StoreKit periods are: 12 months is a year of 365 days, not 360.
        return AdaptySubscriptionPeriod(period.numberOfUnits, unit).normalize
    }

    /// The amount without `Double` noise: `19.990000000000002` would round up to an extra cent.
    private static func decimal(_ amount: Double) -> Decimal? {
        Decimal(string: String(format: "%.6f", amount), locale: Locale(identifier: "en_US_POSIX"))
    }

    /// `amount` paid for `period` `repeatCount` times, per one `target`, written like `price.localizedString`.
    private static func format(_ amount: Double, per target: AdaptySubscriptionPeriod.Unit, period: Dev_PreviewProduct.Subscription.Period, repeatCount: Int = 1, price: Dev_PreviewProduct.Price) -> String? {
        guard let amount = decimal(amount), let displayAmount = decimal(price.amount),
              let pricePerPeriod = Self.period(period).price(amount, per: target, repeatCount: repeatCount)
        else { return nil }
        return AdaptyPriceStyle.formatRoundedUp(
            pricePerPeriod,
            displayPrice: price.localizedString,
            price: displayAmount,
            style: .init(code: price.currencyCode, locale: .current)
        )
    }

    private static func pricePer(_ target: AdaptySubscriptionPeriod.Unit, preview: Dev_PreviewProduct) -> String? {
        guard let price = preview.price, let subscription = preview.subscription else { return nil }
        return format(price.amount, per: target, period: subscription.period, price: price)
    }

    private static func offerPricePer(_ target: AdaptySubscriptionPeriod.Unit, preview: Dev_PreviewProduct) -> String? {
        guard let offer = preview.subscription?.offer,
              let offerPrice = offer.price else { return nil }
        let offerAmount = offerPrice.amount

        let (effectiveAmount, repeatCount): (Double, Int) =
            switch offer.paymentMode {
            case "pay_up_front":
                (offerAmount, offer.numberOfPeriods)
            case "free_trial":
                (0, 1)
            default: // pay_as_you_go and unknown
                (offerAmount, 1)
            }

        return format(effectiveAmount, per: target, period: offer.period, repeatCount: repeatCount, price: offerPrice)
    }
}

#endif
