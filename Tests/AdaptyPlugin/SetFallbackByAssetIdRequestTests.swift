//
//  SetFallbackByAssetIdRequestTests.swift
//  AdaptyTests
//

@testable import AdaptyPlugin
import Foundation
import Testing

struct SetFallbackByAssetIdRequestTests {
    private struct ErrorEnvelope: Decodable {
        struct Payload: Decodable {
            let adaptyCode: Int
            let message: String

            enum CodingKeys: String, CodingKey {
                case adaptyCode = "adapty_code"
                case message
            }
        }

        let error: Payload
    }

    @Test("an asset the wrapper cannot resolve fails as decodingFailed, like a missing fallback file")
    func unresolvedAssetIsDecodingFailed() async throws {
        await AdaptyPlugin.register(setFallbackRequests: { _ in nil })

        let response = await AdaptyPlugin.execute(
            withJson: Data(##"""
            {
                "method": "set_fallback",
                "asset_id": "missing.json"
            }
            """##.utf8)
        )

        let envelope = try JSONDecoder().decode(ErrorEnvelope.self, from: response)

        // 2006 == decodingFailed, what Adapty.setFallback(fileURL:) returns for an unreadable file.
        #expect(envelope.error.adaptyCode == 2006)
        #expect(envelope.error.message.contains("missing.json"))
    }
}
