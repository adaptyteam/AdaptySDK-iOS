//
//  Backend.Configuration.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 30.10.2023
//

import Foundation
import Network

extension Backend {
    typealias ProxyConfiguration = (host: String, port: UInt16)

    struct Configuration {
        let cluster: AdaptyServerCluster
        let devBaseUrls: [AdaptyServerKind: URL]?
        let proxy: ProxyConfiguration?
        let protocolClasses: [AnyClass]?

        init(
            cluster: AdaptyServerCluster = .default,
            devBaseUrls: [AdaptyServerKind: URL]? = nil,
            proxy: (host: String, port: UInt16)? = nil,
            protocolClasses: [AnyClass]? = nil
        ) {
            self.cluster = cluster
            self.devBaseUrls = devBaseUrls
            self.proxy = proxy
            self.protocolClasses = protocolClasses
        }
    }
}

extension URLSessionConfiguration {
    func setProxy(_ proxy: Backend.ProxyConfiguration?) {
        guard let proxy else { return }
        if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
            proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy:
                .hostPort(
                    host: .init(proxy.host),
                    port: .init(integerLiteral: proxy.port)
                )
            )]
            return
        }

        #if os(macOS)
        connectionProxyDictionary = [
            String(kCFNetworkProxiesHTTPEnable): 1,
            String(kCFNetworkProxiesHTTPProxy): proxy.host,
            String(kCFNetworkProxiesHTTPPort): proxy.port,
            String(kCFNetworkProxiesHTTPSEnable): 1,
            String(kCFNetworkProxiesHTTPSProxy): proxy.host,
            String(kCFNetworkProxiesHTTPSPort): proxy.port,
        ]
        #else
        connectionProxyDictionary = [
            String(kCFNetworkProxiesHTTPEnable): 1,
            String(kCFNetworkProxiesHTTPProxy): proxy.host,
            String(kCFNetworkProxiesHTTPPort): proxy.port
        ]
        #endif
    }
}
