//
//  AdaptyConfiguration.Builder+Decodable.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 23.04.2024.
//

import AdaptyLogger
import Foundation

extension AdaptyConfiguration.Builder: Decodable {
    private enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case customerUserId = "customer_user_id"
        case customerIdentityParameters = "customer_identity_parameters"
        case observerMode = "observer_mode"
        case idfaCollectionDisabled = "apple_idfa_collection_disabled"
        case ipAddressCollectionDisabled = "ip_address_collection_disabled"
        case adaptyAttributionEnabled = "adapty_attribution_enabled"
        case clearDataOnBackup = "clear_data_on_backup"
        case backendProxyHost = "backend_proxy_host"
        case backendProxyPort = "backend_proxy_port"

        case storeMessagesHandling = "store_messages_handling"
        case transactionFinishBehavior = "transaction_finish_behavior"
        case logLevel = "log_level"

        case crossPlatformSDKName = "cross_platform_sdk_name"
        case crossPlatformSDKVersion = "cross_platform_sdk_version"

        case serverCluster = "server_cluster"
    }

    public convenience init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let proxy: (host: String, port: UInt16)? =
            if let host = try container.decodeIfPresent(String.self, forKey: .backendProxyHost),
            let port = try container.decodeIfPresent(UInt16.self, forKey: .backendProxyPort) {
                (host: host, port: port)
            } else {
                nil
            }

        let crossPlatformSDK: (name: String, version: String)? =
            if let name = try container.decodeIfPresent(String.self, forKey: .crossPlatformSDKName),
            let version = try container.decodeIfPresent(String.self, forKey: .crossPlatformSDKVersion) {
                (name: name, version: version)
            } else {
                nil
            }

        let customerIdentityParameters = try container.decodeIfPresent(CustomerIdentityParameters.self, forKey: .customerIdentityParameters)

        try self.init(
            apiKey: container.decode(String.self, forKey: .apiKey),
            customerUserId: container.decodeIfPresent(String.self, forKey: .customerUserId),
            appAccountToken: customerIdentityParameters?.appAccountToken,
            observerMode: container.decodeIfPresent(Bool.self, forKey: .observerMode),
            storeMessagesHandling: container.decodeIfPresent(AdaptyConfiguration.StoreMessagesHandling.self, forKey: .storeMessagesHandling),
            idfaCollectionDisabled: container.decodeIfPresent(Bool.self, forKey: .idfaCollectionDisabled),
            ipAddressCollectionDisabled: container.decodeIfPresent(Bool.self, forKey: .ipAddressCollectionDisabled),
            adaptyAttributionEnabled: container.decodeIfPresent(Bool.self, forKey: .adaptyAttributionEnabled),
            callbackDispatchQueue: nil,
            clearDataOnBackup: container.decodeIfPresent(Bool.self, forKey: .clearDataOnBackup),
            serverCluster: container.decodeIfPresent(AdaptyServerCluster.self, forKey: .serverCluster),
            devBaseUrls: [:],
            backendProxy: proxy,
            transactionFinishBehavior: nil,
            logLevel: container.decodeIfPresent(AdaptyLog.Level.self, forKey: .logLevel),
            crossPlatformSDK: crossPlatformSDK,
            urlProtocolClasses: nil
        )
    }
}
