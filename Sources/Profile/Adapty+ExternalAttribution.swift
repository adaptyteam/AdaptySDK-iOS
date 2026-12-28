//
//  Adapty+ExternalAttribution.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 26.11.2024.
//

import AdaptyCodable
import Foundation

extension Adapty {

    public nonisolated static func setIntegrationIdentifier(
        _ identifiers: AdaptyIntegrationIdentifier...
    ) async throws(AdaptyError) {
        try await setIntegrationIdentifiers(identifiers)
    }

    package nonisolated static func setIntegrationIdentifiers(
        _ identifiers: [AdaptyIntegrationIdentifier]
    ) async throws(AdaptyError) {
        try await withActivatedSDK(methodName: .setIntegrationIdentifiers, logParams: identifiers.asDictionary) { sdk throws(AdaptyError) in
            try await sdk.setIntegrationIdentifiers(identifiers)
        }
    }

    private func setIntegrationIdentifiers(
        _ identifiers: [AdaptyIntegrationIdentifier]
    ) async throws(AdaptyError) {
        let userId = try await createdProfileManager.userId
        try await Adapty.trackEvent(
            .setIntegrationIdentifiers(.init(identifiers: identifiers)),
            for: userId
        )
    }

    /// Updates external attribution data associated with the profile.
    ///
    /// A successful return does not mean that the data has already been processed or that the profile has already been updated.
    ///
    /// Read more on the [Adapty Documentation](https://docs.adapty.io/docs/attribution-integration)
    ///
    /// - Parameter attribution: Attribution data supplied by the provider.
    /// - Parameter provider: The external attribution provider.
    public nonisolated static func updateExternalAttribution(
        _ attribution: [AnyHashable: Any],
        provider: AdaptyExternalAttributionProvider
    ) async throws(AdaptyError) {
        let attributionJson: String
        do {
            attributionJson = try JSONSerialization.jsonString(from: attribution)
        } catch {
            throw .wrongAttributeData(error)
        }

        try await updateExternalAttribution(
            attributionJson,
            provider: provider
        )
    }

    package nonisolated static func updateExternalAttribution(
        _ attributionJson: String,
        provider: AdaptyExternalAttributionProvider
    ) async throws(AdaptyError) {
        let logParams: EventParameters = [
            "provider": provider
        ]
        try await withActivatedSDK(methodName: .updateExternalAttributionData, logParams: logParams) { sdk throws(AdaptyError) in
            try await sdk.updateExternalAttribution(
                attributionJson,
                provider: provider
            )
        }
    }

    private func updateExternalAttribution(
        _ attributionJson: String,
        provider: AdaptyExternalAttributionProvider
    ) async throws(AdaptyError) {
        let userId = try await createdProfileManager.userId
        try await Adapty.trackEvent(
            .setExternalAttributionData(.init(provider: provider, attributionJson: attributionJson)),
            for: userId
        )
    }
}
