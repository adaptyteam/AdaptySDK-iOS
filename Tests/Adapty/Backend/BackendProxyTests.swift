//
//  BackendProxyTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

struct BackendProxyTests {
    private func makeProxy(port: UInt16) -> Backend.ProxyConfiguration? {
        AdaptyConfiguration.builder(withAPIKey: "public_live_12345678.abcdefghijklmnopqrstuvwxyz")
            .with(proxy: "127.0.0.1", port: port)
            .build()
            .backend.proxy
    }

    @Test
    func builderPassesProxyToSession() throws {
        let proxy = try #require(makeProxy(port: 8888))
        #expect(proxy.host == "127.0.0.1")
        #expect(proxy.port == 8888)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.setProxy(proxy)
        if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
            #expect(configuration.proxyConfigurations.count == 1)
        } else {
            #expect(configuration.connectionProxyDictionary?.isEmpty == false)
        }
    }
}
