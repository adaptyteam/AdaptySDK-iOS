//
//  FetchRefundSaverSettingsRequest.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Foundation

private struct FetchRefundSaverSettingsRequest: BackendRequest {
    let endpoint = HTTPEndpoint(
        method: .get,
        path: "/sdk/purchase/profile/refund-saver/settings/"
    )
    let headers: HTTPHeaders
    let stamp = Log.stamp
    let requestName = BackendRequestName.fetchRefundSaverSettings

    init(userId: AdaptyUserId) {
        headers = HTTPHeaders()
            .setUserProfileId(userId)
    }
}

private typealias ResponseBody = Backend.Response.Data<AdaptyRefundSaverSettings>

extension Backend.MainExecutor {
    func fetchRefundSaverSettings(
        userId: AdaptyUserId
    ) async throws(HTTPError) -> AdaptyRefundSaverSettings {
        let request = FetchRefundSaverSettingsRequest(
            userId: userId
        )
        let response: HTTPResponse<ResponseBody> = try await perform(request)
        return response.body.value
    }
}
