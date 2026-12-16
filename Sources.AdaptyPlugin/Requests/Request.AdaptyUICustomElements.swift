//
//  Request.AdaptyUICustomElements.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) import AdaptyUIBuilder
import Foundation

// Experimental custom elements wire v1. Arguments decode through the SlotWire DTOs, so a malformed
// request (DecodingError or SlotWireError) answers through the decoding-failed error branch.

extension Request {
    struct AdaptyUISubscribeCustomElements: AdaptyPluginRequest {
        static let method = SlotWire.methodSubscribe

        let wire: SlotSubscribeRequestV1

        init(from decoder: any Decoder) throws {
            wire = try SlotSubscribeRequestV1(from: decoder)
        }

        func execute() async throws -> AdaptyJsonData {
            await executeOnMain()
        }

        @MainActor
        private func executeOnMain() -> AdaptyJsonData {
            CustomElementRouter.current.subscribe(wire)
        }
    }

    struct AdaptyUIUnsubscribeCustomElements: AdaptyPluginRequest {
        static let method = SlotWire.methodUnsubscribe

        let wire: SlotUnsubscribeRequestV1

        init(from decoder: any Decoder) throws {
            wire = try SlotUnsubscribeRequestV1(from: decoder)
        }

        func execute() async throws -> AdaptyJsonData {
            await executeOnMain()
        }

        @MainActor
        private func executeOnMain() -> AdaptyJsonData {
            CustomElementRouter.current.unsubscribe(wire)
        }
    }

    struct AdaptyUISendCustomElementMessage: AdaptyPluginRequest {
        static let method = SlotWire.methodSend

        let wire: SlotSendRequestV1

        init(from decoder: any Decoder) throws {
            wire = try SlotSendRequestV1(from: decoder)
        }

        func execute() async throws -> AdaptyJsonData {
            await executeOnMain()
        }

        @MainActor
        private func executeOnMain() async -> AdaptyJsonData {
            await CustomElementRouter.current.send(wire)
        }
    }

    struct AdaptyUISurrenderCustomElement: AdaptyPluginRequest {
        static let method = SlotWire.methodSurrender

        let wire: SlotSurrenderRequestV1

        init(from decoder: any Decoder) throws {
            wire = try SlotSurrenderRequestV1(from: decoder)
        }

        func execute() async throws -> AdaptyJsonData {
            await executeOnMain()
        }

        @MainActor
        private func executeOnMain() -> AdaptyJsonData {
            CustomElementRouter.current.surrender(wire)
        }
    }
}

#endif
