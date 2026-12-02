//
//  PluginErrorCodeTests.swift
//  AdaptyTests
//

@testable import AdaptyPlugin
import AdaptyUI
import Testing

struct PluginErrorCodeTests {
    @Test("a failed call keeps the AdaptyUIError code")
    func adaptyUIErrorCodeIsKept() {
        let error = AdaptyPluginError.callFailed(AdaptyUIError.platformNotSupported)

        #expect(error.errorCode == AdaptyUIError.Code.platformNotSupported.rawValue)
    }

    @Test("a failed call keeps an AdaptyPluginError as is")
    func adaptyPluginErrorIsKept() {
        let thrown = AdaptyPluginError.wrongParam("bad param")
        let error = AdaptyPluginError.callFailed(thrown)

        #expect(error.errorCode == thrown.errorCode)
        #expect(error.message == thrown.message)
        #expect(error.detail == thrown.detail)
    }
}
