import AdaptyCodable
@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Image Playback Parsing", .tags(.codable))
struct ImagePlaybackParsingTests {
    @Test("An image never has playback, even with playback keys", arguments: [
        Json(##"{"type":"image","asset_id":"image"}"##),
        Json(##"{"type":"image","asset_id":"image","loop":true,"loop_count":2,"start_delay":100}"##),
    ])
    func stillImage(json: Json) throws {
        #expect(try image(json).playback == nil)
    }

    @Test("An animated image reads playback, delays are in ms", arguments: [
        (Json(##"{"type":"animated_image","asset_id":"image"}"##), .default),
        (Json(##"{"type":"animated_image","asset_id":"image","loop":null,"loop_count":null}"##), .default),
        (Json(##"{"type":"animated_image","asset_id":"image","loop_count":2}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 2)),
        (Json(##"{"type":"animated_image","asset_id":"image","loop_count":0}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0)),
        (Json(##"{"type":"animated_image","asset_id":"image","loop_count":-1}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0)),
        (Json(##"{"type":"animated_image","asset_id":"image","loop_count":-3}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0)),
        (Json(##"{"type":"animated_image","asset_id":"image","loop":true,"loop_count":3}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 3)),
        (Json(##"{"type":"animated_image","asset_id":"image","loop":false,"loop_count":3}"##), .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1)),
        (Json(##"{"type":"animated_image","asset_id":"image","start_delay":100}"##), .init(startDelay: 0.1, loopDelay: 0, rawLoopCount: 0)),
        (Json(##"{"type":"animated_image","asset_id":"image","start_delay":300,"loop_delay":-100}"##), .init(startDelay: 0.3, loopDelay: 0, rawLoopCount: 0)),
    ] as [(Json, VC.Playback)])
    func animatedImage(json: Json, expected: VC.Playback) throws {
        #expect(try image(json).playback == expected)
    }

    @Test("Both image types keep the image fields", arguments: [
        Json(##"{"type":"image","asset_id":"image","aspect":"stretch","tint":"#FF0000FF"}"##),
        Json(##"{"type":"animated_image","asset_id":"image","aspect":"stretch","tint":"#FF0000FF"}"##),
    ])
    func imageFields(json: Json) throws {
        let value = try image(json)
        #expect(value.aspect == .stretch)
        #expect(value.tint != nil)
    }

    @Test("A color asset or a non-boolean loop fails decoding", arguments: [
        Json(##"{"type":"image","asset_id":"#FF0000FF"}"##),
        Json(##"{"type":"animated_image","asset_id":"#FF0000FF"}"##),
        Json(##"{"type":"animated_image","asset_id":"image","loop":"normal"}"##),
    ])
    func invalid(json: Json) {
        #expect(throws: DecodingError.self) { try image(json) }
    }

    /// Decodes the way a screen does: the element type picks the schema type.
    private func image(_ json: Json) throws -> VC.Image {
        let element = try JSONDecoder().decode(
            Schema.Element.self,
            from: json.data,
            with: .init(from: .init(device: .phone), isLegacy: false)
        )
        guard case let .simpleElement(value) = element.node else { throw TestError.expectedImage }
        return try #require((value as? Schema.AnimatedImage)?.image ?? value as? Schema.Image)
    }

    enum TestError: Error {
        case expectedImage
    }
}
