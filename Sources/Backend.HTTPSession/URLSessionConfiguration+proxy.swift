//
//  URLSessionConfiguration+proxy.swift
//  AdaptySDK
//

import Foundation

extension URLSessionConfiguration {
    /// Routes both `http://` and `https://` requests of the session through the proxy.
    func setProxy(host: String, port: Int) {
        connectionProxyDictionary = [
            String(kCFNetworkProxiesHTTPEnable): 1,
            String(kCFNetworkProxiesHTTPProxy): host,
            String(kCFNetworkProxiesHTTPPort): port,
            // The `kCFNetworkProxiesHTTPS*` constants are marked unavailable on iOS and visionOS,
            // so the keys are spelled out. Checked on iOS 16.4 and 27.2.
            "HTTPSEnable": 1,
            "HTTPSProxy": host,
            "HTTPSPort": port,
        ]
    }
}
