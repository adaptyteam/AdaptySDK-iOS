import AdaptyCodable
@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Box length parsing", .tags(.codable))
struct BoxLengthParsingTests {
    @Test("Explicit sizing preserves both bounds", arguments: [
        (Json(#"{"sizing":"fill"}"#), .fill(min: nil, max: nil)),
        (Json(#"{"sizing":"fill","min":10}"#), .fill(min: .point(10), max: nil)),
        (Json(#"{"sizing":"fill","max":20}"#), .fill(min: nil, max: .point(20))),
        (Json(#"{"sizing":"fill","min":10,"max":20}"#), .fill(min: .point(10), max: .point(20))),
        (Json(#"{"sizing":"hug"}"#), .hug(min: nil, max: nil)),
        (Json(#"{"sizing":"hug","min":10}"#), .hug(min: .point(10), max: nil)),
        (Json(#"{"sizing":"hug","max":20}"#), .hug(min: nil, max: .point(20))),
        (Json(#"{"sizing":"hug","min":10,"max":20}"#), .hug(min: .point(10), max: .point(20))),
        (Json(#"{"sizing":null}"#), .hug(min: nil, max: nil)),
        (Json(#"{"sizing":null,"min":10}"#), .hug(min: .point(10), max: nil)),
        (Json(#"{"sizing":null,"max":20}"#), .hug(min: nil, max: .point(20))),
        (Json(#"{"sizing":null,"min":10,"max":20}"#), .hug(min: .point(10), max: .point(20))),
        (Json(#"{"sizing":"flexible"}"#), .flexible(min: nil, max: nil)),
        (Json(#"{"sizing":"flexible","min":10,"max":20}"#), .flexible(min: .point(10), max: .point(20))),
        (Json(#"{"sizing":"future"}"#), .unknown(min: nil, max: nil)),
        (Json(#"{"sizing":"future","min":10}"#), .unknown(min: .point(10), max: nil)),
        (Json(#"{"sizing":"future","max":20}"#), .unknown(min: nil, max: .point(20))),
        (Json(#"{"sizing":"future","min":10,"max":20}"#), .unknown(min: .point(10), max: .point(20))),
    ] as [(Json, VC.Box.Length)])
    func sizing(json: Json, expected: VC.Box.Length) throws {
        try check(json.decode(Schema.Box.Length.self), expected)
    }

    @Test("Legacy lengths migrate to fill, hug or flexible", arguments: [
        (Json(#"{"min":10}"#), .flexible(min: .point(10), max: nil)),
        (Json(#"{"max":20}"#), .flexible(min: nil, max: .point(20))),
        (Json(#"{"min":10,"max":20}"#), .flexible(min: .point(10), max: .point(20))),
        (Json(#"{"shrink":30}"#), .hug(min: .point(30), max: nil)),
        (Json(#"{"shrink":30,"min":10}"#), .flexible(min: .point(10), max: nil)),
        (Json(#"{"shrink":30,"max":20}"#), .hug(min: .point(30), max: .point(20))),
        (Json(#"{"shrink":30,"min":10,"max":20}"#), .flexible(min: .point(10), max: .point(20))),

        (Json(#"{"fill_max":true}"#), .fill(min: nil, max: nil)),
        (Json(#"{"fill_max":true,"min":10}"#), .fill(min: .point(10), max: nil)),
        (Json(#"{"fill_max":true,"max":20}"#), .fill(min: nil, max: .point(20))),
        (Json(#"{"fill_max":true,"min":10,"max":20}"#), .fill(min: .point(10), max: .point(20))),
        (Json(#"{"fill_max":true,"shrink":30}"#), .fill(min: nil, max: nil)),
        (Json(#"{"fill_max":true,"shrink":30,"min":10}"#), .fill(min: .point(10), max: nil)),
        (Json(#"{"fill_max":true,"shrink":30,"max":20}"#), .fill(min: nil, max: .point(20))),
        (Json(#"{"fill_max":true,"shrink":30,"min":10,"max":20}"#), .fill(min: .point(10), max: .point(20))),

        (Json(#"{"fill_max":false,"min":10}"#), .flexible(min: .point(10), max: nil)),
        (Json(#"{"fill_max":false,"max":20}"#), .flexible(min: nil, max: .point(20))),
        (Json(#"{"fill_max":false,"min":10,"max":20}"#), .flexible(min: .point(10), max: .point(20))),
        (Json(#"{"fill_max":false,"shrink":30}"#), .hug(min: .point(30), max: nil)),
        (Json(#"{"fill_max":false,"shrink":30,"min":10}"#), .flexible(min: .point(10), max: nil)),
        (Json(#"{"fill_max":false,"shrink":30,"max":20}"#), .hug(min: .point(30), max: .point(20))),
        (Json(#"{"fill_max":false,"shrink":30,"min":10,"max":20}"#), .flexible(min: .point(10), max: .point(20))),
    ] as [(Json, VC.Box.Length)])
    func legacy(json: Json, expected: VC.Box.Length) throws {
        try check(json.decode(Schema.Box.Length.self), expected)
    }

    @Test("Only the winning keys are decoded", arguments: [
        (Json(#"{"sizing":"fill","fill_max":"bad","shrink":"bad"}"#), .fill(min: nil, max: nil)),
        (Json(#"{"sizing":"hug","fill_max":true,"shrink":30}"#), .hug(min: nil, max: nil)),
        (Json(#"{"sizing":null,"fill_max":true,"shrink":30}"#), .hug(min: nil, max: nil)),
        (Json(#"{"sizing":null,"min":10,"fill_max":"bad","shrink":"bad"}"#), .hug(min: .point(10), max: nil)),
        (Json(#"{"sizing":"future","fill_max":"bad","shrink":"bad","max":20}"#), .unknown(min: nil, max: .point(20))),
        (Json(#"{"min":10,"shrink":"bad"}"#), .flexible(min: .point(10), max: nil)),
        (Json(#"{"fill_max":true,"shrink":"bad"}"#), .fill(min: nil, max: nil)),
        (Json(#"{"point":10,"sizing":"fill","min":20}"#), .fixed(.point(10))),
    ] as [(Json, VC.Box.Length)])
    func precedence(json: Json, expected: VC.Box.Length) throws {
        try check(json.decode(Schema.Box.Length.self), expected)
    }

    @Test("Units and bounds are preserved without normalization", arguments: [
        (Json("10"), .fixed(.point(10))),
        (Json(#"{"point":10}"#), .fixed(.point(10))),
        (Json(#"{"screen":0.5}"#), .fixed(.screen(0.5))),
        (Json(#"{"safe_area":"start"}"#), .fixed(.safeArea(.start))),
        (Json(#"{"safe_area":"end"}"#), .fixed(.safeArea(.end))),
        (Json(#"{"value":10}"#), .fixed(.point(10))),
        (Json(#"{"value":10,"unit":"point"}"#), .fixed(.point(10))),
        (Json(#"{"value":0.5,"unit":"screen"}"#), .fixed(.screen(0.5))),
        (Json(#"{"shrink":0}"#), .hug(min: .point(0), max: nil)),
        (Json(#"{"min":100,"max":50}"#), .flexible(min: .point(100), max: .point(50))),
        (Json(#"{"sizing":"fill","min":0,"max":0}"#), .fill(min: .point(0), max: .point(0))),
        (Json(#"{"sizing":"hug","min":{"safe_area":"end"},"max":{"screen":0.5}}"#), .hug(min: .safeArea(.end), max: .screen(0.5))),
    ] as [(Json, VC.Box.Length)])
    func units(json: Json, expected: VC.Box.Length) throws {
        try check(json.decode(Schema.Box.Length.self), expected)
    }

    @Test("An empty length or an invalid active field fails decoding", arguments: [
        Json("{}"), Json(#"{"fill_max":false}"#), Json(#"{"fill_max":"true","min":10}"#),
        Json(#"{"sizing":12,"min":10}"#), Json(#"{"sizing":"hug","min":"bad"}"#),
        Json(#"{"sizing":"future","max":"bad"}"#), Json(#"{"fill_max":true,"min":"bad"}"#),
        Json(#"{"min":"bad","shrink":10}"#), Json(#"{"shrink":"bad","max":20}"#),
    ])
    func invalidLength(json: Json) {
        #expect(throws: DecodingError.self) { try json.decode(Schema.Box.Length.self) }
    }

    @Test("A box decodes its axes independently")
    func boxAxes() throws {
        let box = try decodeBox(Json(#"{"type":"box","width":{"sizing":"fill","min":10},"height":{"shrink":20}}"#))
        check(try #require(box.width), .fill(min: .point(10), max: nil))
        check(try #require(box.height), .hug(min: .point(20), max: nil))

        let invalid = try decodeBox(Json(#"{"type":"box","width":{"sizing":false},"height":{"sizing":null}}"#))
        #expect(invalid.width == nil)
        check(try #require(invalid.height), .hug(min: nil, max: nil))

        let absent = try decodeBox(Json(#"{"type":"box","height":null}"#))
        #expect(absent.width == nil)
        #expect(absent.height == nil)
    }

    private func decodeBox(_ json: Json) throws -> Schema.Box {
        try JSONDecoder().decode(Schema.Box.self, from: json.data, with: .init(from: .init(device: .phone), isLegacy: false))
    }

    private func check(_ actual: VC.Box.Length, _ expected: VC.Box.Length) {
        switch (actual, expected) {
        case let (.fixed(value), .fixed(expectedValue)):
            checkUnit(value, expectedValue)
        case let (.fill(min, max), .fill(lower, upper)),
             let (.hug(min, max), .hug(lower, upper)),
             let (.flexible(min, max), .flexible(lower, upper)),
             let (.unknown(min, max), .unknown(lower, upper)):
            checkUnit(min, lower)
            checkUnit(max, upper)
        default:
            Issue.record("Expected \(expected), got \(actual)")
        }
    }

    private func checkUnit(_ actual: VC.Unit?, _ expected: VC.Unit?) {
        switch (actual, expected) {
        case (nil, nil): break
        case let (.point(value), .point(target)), let (.screen(value), .screen(target)): #expect(value == target)
        case let (.safeArea(value), .safeArea(target)): #expect(value == target)
        default: Issue.record("Expected \(String(describing: expected)), got \(String(describing: actual))")
        }
    }
}
