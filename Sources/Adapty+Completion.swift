//
//  Adapty+Completion.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 19.09.2024
//

import AdaptyCodable
import StoreKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public typealias AdaptyResult<Success> = Swift.Result<Success, AdaptyError>

public typealias AdaptyErrorCompletion = @Sendable (AdaptyError?) -> Void
public typealias AdaptyResultCompletion<Success> = @Sendable (AdaptyResult<Success>) -> Void

public extension Result where Failure == AdaptyError {
    @inlinable
    var error: AdaptyError? {
        switch self {
        case let .failure(error): error
        default: nil
        }
    }
}

package extension AdaptyConfiguration {
    @AdaptyActor
    static var callbackDispatchQueue: DispatchQueue?
}

public extension Adapty {
    /// Use this method to initialize the Adapty SDK.
    ///
    /// Call this method in the `application(_:didFinishLaunchingWithOptions:)`.
    ///
    /// - Parameter apiKey: You can find it in your app settings in [Adapty Dashboard](https://app.adapty.io/) *App settings* > *General*.
    /// - Parameter observerMode: A boolean value controlling [Observer mode](https://docs.adapty.io/docs/observer-vs-full-mode). Turn it on if you handle purchases and subscription status yourself and use Adapty for sending subscription events and analytics
    /// - Parameter customerUserId: User identifier in your system
    /// - Parameter dispatchQueue: Specify the Dispatch Queue where callbacks will be executed
    /// - Parameter completion: Result callback
    nonisolated static func activate(
        _ apiKey: String,
        observerMode: Bool = false,
        customerUserId: String? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await activate(apiKey, observerMode: observerMode, customerUserId: customerUserId)
        }
    }

    /// Use this method to initialize the Adapty SDK.
    ///
    /// Call this method in the `application(_:didFinishLaunchingWithOptions:)`.
    ///
    /// - Parameter configuration: `AdaptyConfiguration` which allows to configure Adapty SDK
    /// - Parameter completion: Result callback
    nonisolated static func activate(
        with configuration: AdaptyConfiguration,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await activate(with: configuration)
        }
    }

    /// Use this method for identifying user with it's user id in your system.
    ///
    /// If you don't have a user id on SDK configuration, you can set it later at any time with `.identify()` method. The most common cases are after registration/authorization when the user switches from being an anonymous user to an authenticated user.
    ///
    /// - Parameters:
    ///   - customerUserId: User identifier in your system.
    ///   - completion: Result callback.
    nonisolated static func identify(
        _ customerUserId: String,
        withAppAccountToken appAccountToken: UUID? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await identify(customerUserId, withAppAccountToken: appAccountToken)
        }
    }

    /// You can logout the user anytime by calling this method.
    /// - Parameter completion: Result callback.
    nonisolated static func logout(
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await logout()
        }
    }

    /// The main function for getting a user profile. Allows you to define the level of access, as well as other parameters.
    ///
    /// The `getProfile` method provides the most up-to-date result as it always tries to query the API. If for some reason (e.g. no internet connection), the Adapty SDK fails to retrieve information from the server, the data from cache will be returned. It is also important to note that the Adapty SDK updates AdaptyProfile cache on a regular basis, in order to keep this information as up-to-date as possible.
    ///
    /// - Parameter completion: the result containing a `AdaptyProfile` object. This model contains info about access levels, subscriptions, and non-subscription purchases. Generally, you have to check only access level status to determine whether the user has premium access to the app.
    nonisolated static func getProfile(
        _ completion: @escaping AdaptyResultCompletion<AdaptyProfile>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getProfile()
        }
    }

    /// You can set optional attributes such as email, phone number, etc, to the user of your app. You can then use attributes to create user [segments](https://docs.adapty.io/v2.0.0/docs/segments) or just view them in CRM.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/setting-user-attributes)
    ///
    /// - Parameter params: use `AdaptyProfileParameters.Builder` class to build this object.
    nonisolated static func updateProfile(
        params: AdaptyProfileParameters,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await updateProfile(params: params)
        }
    }

    /// Updates external attribution data associated with the profile.
    ///
    /// The completion handler is called after the backend accepts the data for
    /// asynchronous processing. A successful completion does not mean that the
    /// data has already been processed or that the profile has already been updated.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/docs/attribution-integration)
    ///
    /// - Parameter attribution: Attribution data supplied by the provider.
    /// - Parameter provider: The external attribution provider.
    /// - Parameter completion: A result containing an optional error.
    nonisolated static func updateExternalAttribution(
        _ attribution: [AnyHashable: Any],
        provider: AdaptyExternalAttributionProvider,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        let attributionJson: String

        do {
            attributionJson = try JSONSerialization.jsonString(from: attribution)
        } catch {
            completion?(.wrongAttributeData(error))
            return
        }

        withCompletion(completion) { () async throws(AdaptyError) in
            try await updateExternalAttribution(attributionJson, provider: provider)
        }
    }

    nonisolated static func setIntegrationIdentifier(
        _ identifiers: AdaptyIntegrationIdentifier...,
        completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await setIntegrationIdentifiers(identifiers)
        }
    }

    nonisolated static func getCurrentInstallationStatus(
        _ completion: @escaping AdaptyResultCompletion<AdaptyInstallationStatus>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getCurrentInstallationStatus()
        }
    }

    /// Adapty allows you remotely configure the products that will be displayed in your app. This way you don't have to hardcode the products and can dynamically change offers or run A/B tests without app releases.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/displaying-products)
    ///
    /// - Parameters:
    ///   - placementId: The identifier of the desired placement. This is the value you specified when you created the placement in the Adapty Dashboard.
    ///   - fetchPolicy:by default SDK will try to load data from server and will return cached data in case of failure. Otherwise use `.returnCacheDataElseLoad` to return cached data if it exists.
    ///   - loadTimeout: This value limits the timeout for this method. If the timeout is reached, cached data or local fallback will be returned.
    ///   - completion: A result containing the ``AdaptyFlow`` object. This model contains the list of the products ids, paywall's identifier, custom payload, and several other properties.
    nonisolated static func getFlow(
        placementId: String,
        fetchPolicy: AdaptyPlacementFetchPolicy = .default,
        loadTimeout: TimeInterval? = nil,
        _ completion: @escaping AdaptyResultCompletion<AdaptyFlow>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getFlow(
                placementId: placementId,
                fetchPolicy: fetchPolicy,
                loadTimeout: loadTimeout
            )
        }
    }

    nonisolated static func getOnboarding(
        placementId: String,
        locale: String? = nil,
        fetchPolicy: AdaptyPlacementFetchPolicy = .default,
        loadTimeout: TimeInterval? = nil,
        _ completion: @escaping AdaptyResultCompletion<AdaptyOnboarding>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getOnboarding(
                placementId: placementId,
                locale: locale,
                fetchPolicy: fetchPolicy,
                loadTimeout: loadTimeout
            )
        }
    }

    nonisolated static func preloadFlows(
        placementIds: [String],
        loadTimeout: TimeInterval? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await preloadFlows(
                placementIds: placementIds,
                loadTimeout: loadTimeout
            )
        }
    }

    nonisolated static func preloadOnboardings(
        placementIds: [String],
        locale: String? = nil,
        loadTimeout: TimeInterval? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await preloadOnboardings(
                placementIds: placementIds,
                locale: locale,
                loadTimeout: loadTimeout
            )
        }
    }

    /// This method enables you to retrieve the paywall from the Default Audience without having to wait for the Adapty SDK to send all the user information required for segmentation to the server.
    ///
    /// - Parameters:
    ///   - placementId: The identifier of the desired placement. This is the value you specified when you created the placement in the Adapty Dashboard.
    ///   - fetchPolicy:by default SDK will try to load data from server and will return cached data in case of failure. Otherwise use `.returnCacheDataElseLoad` to return cached data if it exists.
    ///   - completion: A result containing the ``AdaptyFlow`` object. This model contains the list of the products ids, paywall's identifier, custom payload, and several other properties.
    nonisolated static func getFlowForDefaultAudience(
        placementId: String,
        fetchPolicy: AdaptyPlacementFetchPolicy = .default,
        _ completion: @escaping AdaptyResultCompletion<AdaptyFlow>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getFlowForDefaultAudience(
                placementId: placementId,
                fetchPolicy: fetchPolicy
            )
        }
    }

    nonisolated static func getOnboardingForDefaultAudience(
        placementId: String,
        locale: String? = nil,
        fetchPolicy: AdaptyPlacementFetchPolicy = .default,
        _ completion: @escaping AdaptyResultCompletion<AdaptyOnboarding>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getOnboardingForDefaultAudience(
                placementId: placementId,
                locale: locale,
                fetchPolicy: fetchPolicy
            )
        }
    }

    nonisolated static func preloadFlowsForDefaultAudience(
        placementIds: [String],
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await preloadFlowsForDefaultAudience(
                placementIds: placementIds
            )
        }
    }

    nonisolated static func preloadOnboardingsForDefaultAudience(
        placementIds: [String],
        locale: String? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await preloadOnboardingsForDefaultAudience(
                placementIds: placementIds,
                locale: locale
            )
        }
    }

    /// To set fallback paywalls, use this method. You should pass exactly the same payload you're getting from Adapty backend. You can copy it from Adapty Dashboard.
    ///
    /// Adapty allows you to provide fallback paywalls that will be used when a user opens the app for the first time and there's no internet connection. Or in the rare case when Adapty backend is down and there's no cache on the device.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/ios-displaying-products#fallback-paywalls)
    ///
    /// - Parameters:
    ///   - fileURL:
    ///   - completion: Result callback.
    nonisolated static func setFallback(
        fileURL url: URL,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await setFallback(fileURL: url)
        }
    }

    /// Once you have a ``AdaptyFlowPaywall``, fetch corresponding products array using this method.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/docs/displaying-products)
    ///
    /// - Parameters:
    ///   - paywall: the ``AdaptyFlowPaywall`` for which you want to get a products
    ///   - completion: A result containing the ``AdaptyPaywallProduct`` objects array. The order will be the same as in the paywalls object. You can present them in your UI
    nonisolated static func getPaywallProducts(
        paywall: AdaptyFlowPaywall,
        _ completion: @escaping AdaptyResultCompletion<[AdaptyPaywallProduct]>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getPaywallProducts(paywall: paywall)
        }
    }

    /// Once you have a ``AdaptyFlow``, fetch corresponding products array using this method.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/docs/displaying-products)
    ///
    /// - Parameters:
    ///   - flow: the ``AdaptyFlow`` for which you want to get a products
    ///   - completion: A result containing the ``AdaptyPaywallProduct`` objects array. The order will be the same as in the paywalls object. You can present them in your UI
    nonisolated static func getPaywallProducts(
        flow: AdaptyFlow,
        _ completion: @escaping AdaptyResultCompletion<[AdaptyPaywallProduct]>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getPaywallProducts(flow: flow)
        }
    }

    /// To make the purchase, you have to call this method.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/ios-making-purchases)
    ///
    /// - Parameters:
    ///   - product: a ``AdaptyPaywallProduct`` object retrieved from the paywall.
    ///   - completion: A result containing the ``AdaptyPurchaseResult`` object.
    nonisolated static func makePurchase(
        product: AdaptyPaywallProduct,
        _ completion: @escaping AdaptyResultCompletion<AdaptyPurchaseResult>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await makePurchase(product: product)
        }
    }

    nonisolated static func makePurchase(
        product: AdaptyPromotedProduct,
        _ completion: @escaping AdaptyResultCompletion<AdaptyPurchaseResult>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await makePurchase(product: product)
        }
    }

    nonisolated static func openWebPaywall(
        for product: AdaptyPaywallProduct,
        in presentation: AdaptyWebPresentation = .externalBrowser,
        _ completion: AdaptyErrorCompletion?
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await openWebPaywall(for: product, in: presentation)
        }
    }

    nonisolated static func openWebPaywall(
        for paywall: AdaptyFlowPaywall,
        in presentation: AdaptyWebPresentation = .externalBrowser,
        _ completion: AdaptyErrorCompletion?
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await openWebPaywall(for: paywall, in: presentation)
        }
    }

    nonisolated static func createWebPaywallUrl(
        for product: AdaptyPaywallProduct,
        _ completion: @escaping AdaptyResultCompletion<URL>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await createWebPaywallUrl(for: product)
        }
    }

    nonisolated static func createWebPaywallUrl(
        for paywall: AdaptyFlowPaywall,
        _ completion: @escaping AdaptyResultCompletion<URL>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await createWebPaywallUrl(for: paywall)
        }
    }

    nonisolated static func getUnfinishedTransactions(
        _ completion: @escaping AdaptyResultCompletion<[AdaptyUnfinishedTransaction]>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getUnfinishedTransactions()
        }
    }

    /// You can fetch the StoreKit receipt by calling this method
    ///
    /// If the receipt is not presented on the device, Adapty will try to refresh it by using [SKReceiptRefreshRequest](https://developer.apple.com/documentation/storekit/skreceiptrefreshrequest)
    ///
    /// - Parameters:
    ///   - completion: A result containing the receipt `Data`.
    nonisolated static func getReceipt(
        _ completion: @escaping AdaptyResultCompletion<Data>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getReceipt()
        }
    }

    /// To restore purchases, you have to call this method.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/ios-making-purchases#restoring-purchases)
    ///
    /// - Parameter completion: A result containing the ``AdaptyProfile`` object. This model contains info about access levels, subscriptions, and non-subscription purchases. Generally, you have to check only access level status to determine whether the user has premium access to the app.
    nonisolated static func restorePurchases(
        _ completion: @escaping AdaptyResultCompletion<AdaptyProfile>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await restorePurchases()
        }
    }

    /// Link purchased transaction with paywall's variationId.
    ///
    /// In [Observer mode](https://docs.adapty.io/docs/ios-observer-mode), Adapty SDK doesn't know, where the purchase was made from. If you display products using our [Paywalls](https://docs.adapty.io/docs/paywall) or [A/B Tests](https://docs.adapty.io/docs/ab-test), you can manually assign variation to the purchase. After doing this, you'll be able to see metrics in Adapty Dashboard.
    ///
    /// - Parameters:
    ///   - variationId:  A string identifier of variation. You can get it using variationId property of `AdaptyFlowPaywall`.
    ///   - transaction: A purchased transaction (note, that this method is suitable only for Store Kit version 2) [Transaction](https://developer.apple.com/documentation/storekit/transaction).
    ///   - completion: A result containing an optional error.
    @available(*, deprecated, message: "Use reportTransaction(_:withVariationId:_:) with StoreKit.VerificationResult<StoreKit.Transaction> instead.")
    nonisolated static func reportTransaction(
        _ transaction: StoreKit.Transaction,
        withVariationId variationId: String? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await reportTransaction(transaction, withVariationId: variationId)
        }
    }

    /// Link purchased transaction with paywall's variationId.
    ///
    /// In [Observer mode](https://docs.adapty.io/docs/ios-observer-mode), Adapty SDK doesn't know, where the purchase was made from. If you display products using our [Paywalls](https://docs.adapty.io/docs/paywall) or [A/B Tests](https://docs.adapty.io/docs/ab-test), you can manually assign variation to the purchase. After doing this, you'll be able to see metrics in Adapty Dashboard.
    ///
    /// - Parameters:
    ///   - variationId:  A string identifier of variation. You can get it using variationId property of `AdaptyFlowPaywall`.
    ///   - transaction: A purchased verification result of transaction (note, that this method is suitable only for Store Kit version 2) [VerificationResult](https://developer.apple.com/documentation/storekit/verificationresult).
    ///   - completion: A result containing an optional error.
    nonisolated static func reportTransaction(
        _ transaction: StoreKit.VerificationResult<StoreKit.Transaction>,
        withVariationId variationId: String? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await reportTransaction(transaction, withVariationId: variationId)
        }
    }

    /// Link product purchase result with paywall's variationId.
    ///
    /// In [Observer mode](https://docs.adapty.io/docs/ios-observer-mode), Adapty SDK doesn't know, where the purchase was made from. If you display products using our [Paywalls](https://docs.adapty.io/docs/paywall) or [A/B Tests](https://docs.adapty.io/docs/ab-test), you can manually assign variation to the purchase. After doing this, you'll be able to see metrics in Adapty Dashboard.
    ///
    /// - Parameters:
    ///   - variationId:  A string identifier of variation. You can get it using variationId property of `AdaptyFlowPaywall`.
    ///   - purchaseResult: A product purchase result  (note, that this method is suitable only for Store Kit version 2) [Product.PurchaseResult](https://developer.apple.com/documentation/storekit/product/purchaseresult).
    ///   - completion: A result containing an optional error.
    nonisolated static func reportPurchaseResult(
        _ purchaseResult: StoreKit.Product.PurchaseResult,
        withVariationId variationId: String? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await reportPurchaseResult(purchaseResult, withVariationId: variationId)
        }
    }

    /// Call this method to notify Adapty SDK that a particular flow was shown to the user.
    ///
    /// Adapty helps you measure the performance of your flows. We automatically collect all the metrics related to purchases except for flow views. This is because only you know when the flow was shown to a customer.
    /// Whenever you show a flow to your user, call `.logShowFlow(flow)` to log the event, and it will be accumulated in the flow metrics.
    ///
    /// Read more in the [Adapty Documentation](https://docs.adapty.io/v2.0.0/docs/ios-displaying-products#paywall-analytics).
    ///
    /// - Parameters:
    ///   - paywall: An `AdaptyFlow` object.
    ///   - completion: Result callback.
    nonisolated static func logShowFlow(
        _ flow: AdaptyFlow,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await logShowFlow(flow)
        }
    }

    /// Call this method to update the current user's refund data consent.
    ///
    /// Read more on the [Adapty Documentation](https://adapty.io/docs/refund-saver#obtain-user-consent)
    ///
    /// - Parameters:
    ///   - consent: `Bool` value wehter user gave the consent or not.
    ///   - completion: Result callback.
    nonisolated static func updateCollectingRefundDataConsent(
        _ consent: Bool,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await updateCollectingRefundDataConsent(consent)
        }
    }

    /// Call this method to set the refund preference individually for current user.
    ///
    /// Read more on the [Adapty Documentation](https://adapty.io/docs/refund-saver#set-refund-behavior-for-a-specific-user-in-the-dashboard)
    ///
    /// - Parameters:
    ///   - refundPreference: ``AdaptyRefundPreference`` value.
    ///   - completion: Result callback.
    nonisolated static func updateRefundPreference(
        _ refundPreference: AdaptyRefundPreference,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await updateRefundPreference(refundPreference)
        }
    }

    /// Fetches the current user's Refund Saver settings as they are stored on the Adapty server.
    ///
    /// Values sent with ``updateCollectingRefundDataConsent(_:_:)`` and ``updateRefundPreference(_:_:)``
    /// reach the server with a delay (up to about 15 minutes), so recent updates may not be reflected yet.
    ///
    /// - Parameter completion: Result callback.
    nonisolated static func getServerRefundSaverSettings(
        _ completion: @escaping AdaptyResultCompletion<AdaptyRefundSaverSettings>
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await getServerRefundSaverSettings()
        }
    }
}

#if os(iOS) || os(visionOS)
@available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
public extension Adapty {
    /// Returns a snapshot of pending App Store message types through a completion handler.
    ///
    /// - Parameter completion: Receives the current unique message types on the configured callback queue.
    nonisolated static func getPendingStoreMessageTypes(
        _ completion: @escaping @Sendable (Set<AdaptyStoreMessageType>) -> Void
    ) {
        withCompletion(completion) {
            await getPendingStoreMessageTypes()
        }
    }

    #if canImport(UIKit)
    /// Displays pending App Store messages in an explicit or best-effort window scene.
    ///
    /// - Parameters:
    ///   - filter: The message types to display, or `nil` for all current pending messages.
    ///   - scene: The exact scene to use, or `nil` to resolve one before each display call.
    ///   - completion: Receives a public presentation error, or `nil` after a best-effort pass.
    nonisolated static func showStoreMessages(
        for filter: Set<AdaptyStoreMessageType>? = nil,
        in scene: UIWindowScene? = nil,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await showStoreMessages(for: filter, in: scene)
        }
    }
    #endif

    /// Displays pending App Store messages through a SwiftUI presentation action.
    ///
    /// - Parameters:
    ///   - filter: The message types to display, or `nil` for all current pending messages.
    ///   - action: The action from `EnvironmentValues.displayStoreKitMessage` for the current view.
    ///   - completion: Receives a public presentation error, or `nil` after a best-effort pass.
    @MainActor
    static func showStoreMessages(
        for filter: Set<AdaptyStoreMessageType>? = nil,
        using action: DisplayMessageAction,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await showStoreMessages(for: filter, using: action)
        }
    }
}
#endif

public extension AdaptyUnfinishedTransaction {
    nonisolated func finish(
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) { () async throws(AdaptyError) in
            try await finish()
        }
    }
}

private func withCompletion(
    _ completion: AdaptyErrorCompletion? = nil,
    from operation: @escaping @Sendable () async throws(AdaptyError) -> Void
) {
    guard let completion else {
        Task {
            try? await operation()
        }
        return
    }

    Task {
        do throws(AdaptyError) {
            try await operation()
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(nil)
            }
        } catch {
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(error)
            }
        }
    }
}

private func withCompletion<T: Sendable>(
    _ completion: AdaptyResultCompletion<T>?,
    from operation: @escaping @Sendable () async throws(AdaptyError) -> T
) {
    guard let completion else {
        Task {
            _ = try? await operation()
        }
        return
    }

    Task {
        do throws(AdaptyError) {
            let result = try await operation()
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(.success(result))
            }
        } catch {
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(.failure(error))
            }
        }
    }
}

private func withCompletion<T: Sendable>(
    _ completion: @escaping @Sendable (T) -> Void,
    from operation: @escaping @Sendable () async -> T
) {
    Task {
        let value = await operation()
        await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
            completion(value)
        }
    }
}
