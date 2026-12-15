//
//  AdaptySystemEventParameters.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 29.03.2023
//

import AdaptyCodable
import Foundation

package protocol AdaptySystemEventParameters: Sendable, Encodable {}

private enum CodingKeys: String, CodingKey {
    case name = "event_name"
    case stamp = "sdk_flow_id"
    case requestData = "request_data"
    case responseData = "response_data"
    case eventData = "event_data"

    case backendRequestId = "api_request_id"
    case success
    case error
    case metrics
    case headers
}

typealias EventParameters = [String: (any Sendable & Encodable)?]

extension EventParameters {
    var removeNil: EventParameters {
        var result: EventParameters = [:]
        for (key, value) in self {
            guard let value else { continue }
            result[key] = value
        }
        return result
    }
}

private extension Encoder {
    func encode(_ params: EventParameters?) throws {
        guard let params else { return }
        var container = container(keyedBy: AnyCodingKey.self)
        try params.forEach {
            guard let value = $1 else { return }
            try container.encode(value, forKey: AnyCodingKey(stringValue: $0))
        }
    }
}

struct AdaptyBackendAPIRequestParameters: AdaptySystemEventParameters {
    let name: BackendRequestName
    let stamp: String
    let params: EventParameters?

    init(requestName: BackendRequestName, requestStamp: String, params: EventParameters? = nil) {
        name = requestName
        stamp = requestStamp
        self.params = params
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("api_request_\(name.rawValue)", forKey: .name)
        try container.encode(stamp, forKey: .stamp)
        try encoder.encode(params)
    }
}

struct AdaptyBackendAPIResponseParameters: AdaptySystemEventParameters {
    let name: BackendRequestName
    let stamp: String
    let backendRequestId: String?
    let metrics: HTTPMetrics?
    let error: String?
    let headers: HTTPHeaders?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("api_response_\(name)", forKey: .name)
        try container.encode(stamp, forKey: .stamp)
        try container.encodeIfPresent(backendRequestId, forKey: .backendRequestId)
        try container.encodeIfPresent(metrics, forKey: .metrics)
        try container.encodeIfPresent(headers, forKey: .headers)

        if let error {
            try container.encode(false, forKey: .success)
            try container.encode(error, forKey: .error)
        } else {
            try container.encode(true, forKey: .success)
        }
    }

    init(requestName: BackendRequestName, requestStamp: String, _ error: Error) {
        let httpError = error as? HTTPError
        name = requestName
        stamp = requestStamp
        backendRequestId = httpError?.headers?.getBackendRequestId()
        metrics = httpError?.metrics
        headers = httpError?.headers?.filtered
        self.error = httpError?.description ?? error.localizedDescription
    }

    init(requestName: BackendRequestName, requestStamp: String, _ response: HTTPResponse<some Sendable>) {
        name = requestName
        stamp = requestStamp
        backendRequestId = response.headers.getBackendRequestId()
        metrics = response.metrics
        headers = response.headers.filtered
        error = nil
    }
}

private extension HTTPHeaders {
    private enum Suffix {
        static let cacheStatus = "cache-status"
    }

    var filtered: HTTPHeaders? {
        let filtered = filter { $0.key.lowercased().hasSuffix(Suffix.cacheStatus) }
        return filtered.nonEmptyOrNil
    }
}

enum MethodName: String {
    case activate
    case identify
    case logout

    case getPendingStoreMessageTypes
    case showStoreMessages

    case getProfile = "get_profile"
    case updateProfile = "update_profile"
    case updateExternalAttribution = "update_external_attribution"
    case updateExternalAttributionData = "update_external_attribution_data"
    case setIntegrationIdentifiers = "set_integration_identifiers"

    case setVariationId = "set_variation_id"
    case manualFinishTransaction = "manual_finish_transaction"

    case reportTransaction = "report_transaction"
    case getPaywallProducts = "get_paywall_products"
    case getProductsIntroductoryOfferEligibilityByStrings = "get_products_introductory_offer_eligibility_by_strings"
    case getReceipt = "get_receipt"
    case makePurchase = "make_purchase"
    case makePromotedPurchase = "make_promoted_purchase"

    case openWebPaywall = "open_web_paywall"
    case createWebPaywallUrl = "create_web_paywall_url"
    case getUnfinishedTransactions = "get_unfinished_transactions"

    case getCurrentInstallationStatus = "get_current_installation_status"
    case restorePurchases = "restore_purchases"

    case preloadFlows = "preload_flows"
    case preloadFlowsForDefaultAudience = "preload_flows_for_default_audience"
    case preloadOnboardings = "preload_onboardings"
    case preloadOnboardingsForDefaultAudience = "preload_onboardings_for_default_audience"

    case getFlow = "get_flow"
    case getOnboarding = "get_onboarding"

    case getFlowForDefaultAudience = "get_flow_for_default_audience"
    case getOnboardingForDefaultAudience = "get_onboarding_for_default_audience"

    case setFallback = "set_fallback_file"

    case logShowFlow = "log_show_flow"

    case presentCodeRedemptionSheet = "present_code_redemption_sheet"

    case updateCollectingRefundDataConsent = "update_collecting_refund_data_consent"
    case updateRefundPreference = "update_refund_preference"
    case getServerRefundSaverSettings = "get_server_refund_saver_settings"

    case persistOnboardingVariationId = "persist_onboarding_variation_id"
}

struct AdaptySDKMethodRequestParameters: AdaptySystemEventParameters {
    let name: MethodName
    let stamp: String
    let params: EventParameters?

    init(methodName: MethodName, stamp: String, params: EventParameters? = nil) {
        name = methodName
        self.stamp = stamp
        self.params = params
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("sdk_request_\(name)", forKey: .name)
        try container.encode(stamp, forKey: .stamp)
        try encoder.encode(params)
    }
}

struct AdaptySDKMethodResponseParameters: AdaptySystemEventParameters {
    let name: MethodName
    let stamp: String?
    let params: EventParameters?
    let error: String?

    init(methodName: MethodName, stamp: String? = nil, params: EventParameters? = nil, error: String? = nil) {
        name = methodName
        self.stamp = stamp
        self.params = params
        self.error = error
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("sdk_response_\(name)", forKey: .name)
        try container.encodeIfPresent(stamp, forKey: .stamp)
        if let error {
            try container.encode(false, forKey: .success)
            try container.encode(error, forKey: .error)
        } else {
            try container.encode(true, forKey: .success)
        }
        try encoder.encode(params)
    }
}

enum AppleMethodName: String {
    case fetchASAToken = "fetch_ASA_Token"
    case fetchProducts = "fetch_products"

    case getAllTransactions = "get_all_transactions"
    case getCurrentEntitlements = "get_current_entitlements"
    case getUnfinishedTransactions = "get_unfinished_transactions"

    case getReceipt = "get_receipt"
    case refreshReceipt = "refresh_receipt"

    case finishTransaction = "finish_transaction"
    case addPayment = "add_payment"
    case productPurchase = "product_purchase"

    case subscriptionInfoStatus = "subscription_info_status"
    case isEligibleForIntroOffer = "is_eligible_for_intro_offer"
}

struct AdaptyAppleRequestParameters: AdaptySystemEventParameters {
    let name: AppleMethodName
    let stamp: String?
    let params: EventParameters?

    init(methodName: AppleMethodName, stamp: String? = nil, params: EventParameters? = nil) {
        name = methodName
        self.stamp = stamp
        self.params = params
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("apple_request_\(name)", forKey: .name)
        try container.encodeIfPresent(stamp, forKey: .stamp)
        try encoder.encode(params)
    }
}

struct AdaptyAppleResponseParameters: AdaptySystemEventParameters {
    let name: AppleMethodName
    let stamp: String?
    let params: EventParameters?
    let error: String?

    init(methodName: AppleMethodName, stamp: String? = nil, params: EventParameters? = nil, error: String? = nil) {
        name = methodName
        self.stamp = stamp
        self.params = params
        self.error = error
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("apple_response_\(name)", forKey: .name)
        try container.encodeIfPresent(stamp, forKey: .stamp)
        try encoder.encode(params)
        if let error {
            try container.encode(false, forKey: .success)
            try container.encode(error, forKey: .error)
        } else {
            try container.encode(true, forKey: .success)
        }
    }
}

struct AdaptyAppleEventQueueHandlerParameters: AdaptySystemEventParameters {
    let eventName: String
    let stamp: String?
    let params: EventParameters?
    let error: String?

    init(eventName: String, stamp: String? = nil, params: EventParameters? = nil, error: String? = nil) {
        self.eventName = eventName
        self.stamp = stamp
        self.params = params
        self.error = error
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("apple_event_\(eventName)", forKey: .name)
        try container.encodeIfPresent(stamp, forKey: .stamp)
        try encoder.encode(params)
        if let error {
            try container.encode(error, forKey: .error)
        }
    }
}

struct AdaptyInternalEventParameters: AdaptySystemEventParameters {
    let eventName: String
    let params: EventParameters?
    let error: String?

    init(eventName: String, params: EventParameters? = nil, error: String? = nil) {
        self.eventName = eventName
        self.params = params
        self.error = error
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("internal_\(eventName)", forKey: .name)
        try encoder.encode(params)
        if let error {
            try container.encode(error, forKey: .error)
        }
    }
}
