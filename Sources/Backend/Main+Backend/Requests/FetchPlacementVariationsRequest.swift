//
//  FetchPlacementVariationsRequest.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 26.03.2024
//

import Foundation

private struct FetchPlacementVariationsRequest: BackendRequest {
    let endpoint: HTTPEndpoint
    let headers: HTTPHeaders
    let queryItems: QueryItems
    let stamp = Log.stamp

    let requestName: BackendRequestName
    let logParams: EventParameters?

    init<Content: PlacementContent>(
        _ type: Content.Type,
        apiKeyPrefix: String,
        userId: AdaptyUserId,
        placementId: String,
        locale: AdaptyLocale,
        audienceCriteria: AdaptyPlacement.AudienceCriteria,
        disableServerCache: Bool
    ) throws(HTTPError) {
        if type == AdaptyFlow.self {
            let md5Hash = "{\"builder_version\":\"\(Adapty.uiBuilderVersion)\",\(audienceCriteria.crossPlacementEligible ? "\"cross_placement_eligibility\":true," : "")\"segment_hash\":\"\(audienceCriteria.segmentId)\",\"store\":\"app_store\"}".md5.hexString

            endpoint = HTTPEndpoint(
                method: .get,
                path: "/sdk/in-apps/\(apiKeyPrefix)/flow/variations/\(placementId)/\(md5Hash)/"
            )

            headers = HTTPHeaders()
                .setUserProfileId(userId)
                .setBuilderVersion(Adapty.uiBuilderVersion)
                .setBuilderConfigurationFormatVersion(Adapty.uiSchemaVersion)
                .setAudienceCriteria(audienceCriteria)

            requestName = .fetchFlowVariations
            logParams = [
                "api_prefix": apiKeyPrefix,
                "placement_id": placementId,
                "segment_id": audienceCriteria.segmentId,
                "builder_version": Adapty.uiBuilderVersion,
                "builder_config_format_version": Adapty.uiSchemaVersion,
                "md5": md5Hash,
                "cross_placement_eligibility": audienceCriteria.crossPlacementEligible,
                "disable_server_cache": disableServerCache,
            ]

        } else if type == AdaptyOnboarding.self {
            let md5Hash = "{\"cross_placement_eligibility\":\(audienceCriteria.crossPlacementEligible ? "true" : "false"),\"locale\":\"\(locale.id.lowercased())\",\"segment_hash\":\"\(audienceCriteria.segmentId)\"}".md5.hexString

            endpoint = HTTPEndpoint(
                method: .get,
                path: "/sdk/in-apps/\(apiKeyPrefix)/onboarding/variations/\(placementId)/\(md5Hash)/"
            )

            headers = HTTPHeaders()
                .setOnboardingLocale(locale)
                .setUserProfileId(userId)
                .setOnboardingUIVersion(AdaptyOnboarding.viewConfigurationVersion)
                .setAudienceCriteria(audienceCriteria)

            requestName = .fetchOnboardingVariations
            logParams = [
                "api_prefix": apiKeyPrefix,
                "placement_id": placementId,
                "locale": locale,
                "segment_id": audienceCriteria.segmentId,
                "md5": md5Hash,
                "cross_placement_eligibility": audienceCriteria.crossPlacementEligible,
                "disable_server_cache": disableServerCache,
            ]
        } else {
            throw .notAvailable("Not available for \(String(describing: Content.self))")
        }

        queryItems = QueryItems().setDisableServerCache(disableServerCache)
    }
}

extension Backend.MainExecutor {
    func fetchPlacementVariations<Content: PlacementContent>(
        _ type: Content.Type,
        apiKeyPrefix: String,
        userId: AdaptyUserId,
        placementId: String,
        locale: AdaptyLocale? = nil,
        audienceCriteria: AdaptyPlacement.AudienceCriteria,
        disableServerCache: Bool
    ) async throws(HTTPError) -> AdaptyPlacement.Draw<Content> {
        let request = try FetchPlacementVariationsRequest(
            type,
            apiKeyPrefix: apiKeyPrefix,
            userId: userId,
            placementId: placementId,
            locale: locale ?? .defaultPlacementLocale,
            audienceCriteria: audienceCriteria,
            disableServerCache: disableServerCache
        )

        let response = try await perform(request, withDecoder: AdaptyPlacement.Draw<Content>.placementVariationsDecoder(
            withUserId: userId,
            withPlacementId: placementId,
            withAudienceCriteria: audienceCriteria,
            withRequestLocale: locale
        ))

        return response.body
    }

    func preloadPlacementVariations<Content: PlacementContent>(
        _ type: Content.Type,
        apiKeyPrefix: String,
        userId: AdaptyUserId,
        placementId: String,
        locale: AdaptyLocale? = nil,
        audienceCriteria: AdaptyPlacement.AudienceCriteria,
        disableServerCache: Bool
    ) async throws(HTTPError) {
        let request = try FetchPlacementVariationsRequest(
            type,
            apiKeyPrefix: apiKeyPrefix,
            userId: userId,
            placementId: placementId,
            locale: locale ?? .defaultPlacementLocale,
            audienceCriteria: audienceCriteria,
            disableServerCache: disableServerCache
        )

        _ = try await perform(
            request,
            withDecoder: AdaptyPlacement.Draw<Content>.persistPlacementVariations(
                withPlacementId: placementId,
                withAudienceCriteria: audienceCriteria,
                withRequestLocale: locale
            )
        )
    }
}
