//
//  Request.GetServerRefundSaverSettings.swift
//  AdaptyPlugin
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Adapty
import Foundation

extension Request {
    struct GetServerRefundSaverSettings: AdaptyPluginRequest {
        static let method = "get_server_refund_saver_settings"

        func execute() async throws -> AdaptyJsonData {
            try .success(await Adapty.getServerRefundSaverSettings())
        }
    }
}
