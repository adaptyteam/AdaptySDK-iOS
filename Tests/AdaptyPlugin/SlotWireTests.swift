//
//  SlotWireTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import CryptoKit
import Foundation
import JavaScriptCore
import SwiftUI
import Testing
import UIKit

/// Custom elements wire v1 codec (Task 0 fixtures) and the context projection.
@Suite("Slot wire v1")
@MainActor
struct SlotWireTests {
    // MARK: - Fixtures

    @Test("the copied fixtures match MANIFEST.sha256")
    func manifestMatchesFixtures() throws {
        let manifest = try String(contentsOf: Fixtures.url("MANIFEST.sha256"), encoding: .utf8)
            .split(separator: "\n")
            .reduce(into: [String: String]()) { result, line in
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count == 2 { result[String(parts[1])] = String(parts[0]) }
            }
        #expect(manifest.count == 18)
        #expect(Set(manifest.keys) == Set(try Fixtures.names()))
        for (name, hash) in manifest {
            let digest = try SHA256.hash(data: Fixtures.data(name)).map { String(format: "%02x", $0) }.joined()
            #expect(digest == hash, "hash of \(name)")
        }
    }

    @Test("every valid fixture decodes and re-encodes to the same JSON; additive fields are dropped")
    func everyFixtureRoundTrips() throws {
        let valid = try Fixtures.names().filter { !$0.hasSuffix(".invalid.json") }
        #expect(valid.count == 15)
        for name in valid {
            let original = try Fixtures.object(name)
            if name.hasPrefix("event-") {
                let event = try decode(SlotSetChangedEventV1.self, original)
                let encoded = try parse(SlotWire.encode(event))
                expectJSONEqual(strip(original, Shape.event), encoded, name)
                continue
            }
            let request = try #require(original["request"] as? [String: Any])
            let response = try #require(original["response"] as? [String: Any])
            let success = try #require(response["success"])
            let (encodedRequest, encodedResponse): (Any, Any)
            switch name {
            case _ where name.hasPrefix("subscribe-"):
                encodedRequest = try parse(SlotWire.encode(decode(SlotSubscribeRequestV1.self, request)))
                encodedResponse = try parse(.success(decode(SlotSubscribeReplyV1.self, success)))
            case _ where name.hasPrefix("unsubscribe"):
                encodedRequest = try parse(SlotWire.encode(decode(SlotUnsubscribeRequestV1.self, request)))
                #expect((success as? NSNumber).map(isBool) == true && (success as? Bool) == true)
                encodedResponse = try parse(.success())
            case _ where name.hasPrefix("send-"):
                encodedRequest = try parse(SlotWire.encode(decode(SlotSendRequestV1.self, request)))
                encodedResponse = try parse(.success(decode(SlotSendReplyV1.self, success)))
            case _ where name.hasPrefix("surrender-"):
                encodedRequest = try parse(SlotWire.encode(decode(SlotSurrenderRequestV1.self, request)))
                encodedResponse = try parse(.success(decode(SlotSurrenderReplyV1.self, success)))
            default:
                Issue.record("unclassified fixture \(name)")
                continue
            }
            expectJSONEqual(request, encodedRequest, "\(name) request")
            let expectedResponse = name.hasPrefix("subscribe-") ? strip(response, Shape.subscribeResponse) : response
            expectJSONEqual(expectedResponse, encodedResponse, "\(name) response")
        }
    }

    @Test("fixtures decode to the expected values")
    func fixturesDecodeToExpectedValues() throws {
        let nulls = try decode(SlotSetChangedEventV1.self, Fixtures.object("event-nulls-and-unsupported.json"))
        #expect(nulls.subscriptionId == "s1")
        #expect(nulls.snapshot.epoch == 1)
        #expect(nulls.snapshot.version == 2)
        let slot = try #require(nulls.snapshot.slots.first)
        #expect(slot.context.payload == nil)
        #expect(slot.context.strings == ["title": nil, "subtitle": "4.8 of 5"])
        #expect(slot.context.bindings["count"] == .number(9_007_199_254_740_991))
        #expect(slot.context.bindings["comment"] == .null)
        #expect(slot.context.bindings["nested"] == .object([
            "tags": .array([.string("a"), .null, .object(["deep": .null])]),
            "flag": .bool(false),
            "empty": .object([:]),
        ]))
        #expect(slot.context.assets == [
            "accent": .missing,
            "hero": .unsupported,
            "logo": .image(url: "https://example.com/logo.png"),
        ])
        #expect(slot.context.isEnabled == false)
        #expect(slot.visibility == AdaptySlotVisibility(visible: true, interactive: false))
        #expect(slot.offer == SlotOfferV1(
            token: 9_007_199_254_740_991,
            kind: .bounded,
            maxWidth: 187.5,
            proposedHeight: nil,
            widthSource: .parent,
            heightPolicy: .contentAdvisory,
            direction: .ltr
        ))

        let both = try decode(SlotSetChangedEventV1.self, Fixtures.object("event-bootstrap-vs-unbounded.json")).snapshot.slots
        #expect(both.map(\.offer?.kind) == [.bootstrap, .unbounded])
        #expect(both.map(\.offer?.maxWidth) == [nil, nil])
        #expect(both.map(\.offer?.direction) == [.ltr, .rtl])
        #expect(both.map(\.offer?.widthSource) == [.unknown, .content])

        let offerNull = try decode(SlotSetChangedEventV1.self, Fixtures.object("event-offer-null.json"))
        #expect(offerNull.snapshot.slots.first?.offer == nil)

        let noHost = try decode(SlotSubscribeReplyV1.self, Fixtures.success("subscribe-no-host.json"))
        #expect(noHost == SlotSubscribeReplyV1(subscriptionId: "s1", snapshot: SlotSetV1(viewId: "v1", epoch: nil, version: 0, slots: [])))

        let send = try decode(SlotSendRequestV1.self, Fixtures.request("send-accepted.json"))
        #expect(send == SlotSendRequestV1(
            viewId: "v1",
            key: SlotKey(epoch: 1, handle: "h1"),
            payload: ["action": .string("like"), "count": .number(1), "meta": .object(["source": .null])]
        ))
        let statuses = try ["accepted", "detached", "disabled", "queue-full", "timed-out"].map {
            try decode(SlotSendReplyV1.self, Fixtures.success("send-\($0).json")).status
        }
        #expect(statuses == [.accepted, .detached, .disabled, .queueFull, .timedOut])

        let surrender = try decode(SlotSurrenderRequestV1.self, Fixtures.request("surrender-applied.json"))
        #expect(surrender == SlotSurrenderRequestV1(viewId: "v1", key: SlotKey(epoch: 1, handle: "h1"), reason: .rendererFailed))
        #expect(try decode(SlotSurrenderReplyV1.self, Fixtures.success("surrender-repeat.json")).applied == false)
        #expect(try decode(SlotUnsubscribeRequestV1.self, Fixtures.request("unsubscribe.json")).subscriptionId == "s1")
    }

    @Test("invalid fixtures are rejected for their reason")
    func invalidFixturesAreRejected() throws {
        let expected: [String: SlotWireError.Reason] = [
            "event-bad-handle-charset.invalid.json": .invalidHandle,
            "event-counter-overflow.invalid.json": .counterOutOfRange,
            "event-duplicate-handle.invalid.json": .duplicateHandle,
        ]
        #expect(Set(try Fixtures.names().filter { $0.hasSuffix(".invalid.json") }) == Set(expected.keys))
        for (name, reason) in expected {
            let data = try Fixtures.data(name)
            expectRejected(name, reason) { _ = try SlotWire.decode(SlotSetChangedEventV1.self, from: data) }
        }
    }

    @Test("malformed sets and requests are rejected for their reason")
    func malformedInputIsRejected() throws {
        let cases: [(String, SlotWireError.Reason, Data)] = try [
            ("epoch omitted", .missingField, mutated(snapshot: { $0["epoch"] = nil })),
            ("version omitted", .missingField, mutated(snapshot: { $0["version"] = nil })),
            ("offer omitted", .missingField, mutated(slot: { $0["offer"] = nil })),
            ("payload omitted", .missingField, mutated(slot: { $0.edit("context") { $0["payload"] = nil } })),
            ("visibility omitted", .missingField, mutated(slot: { $0["visibility"] = nil })),
            ("null epoch with slots", .preHostState, mutated(snapshot: { $0["epoch"] = NSNull(); $0["version"] = 0 })),
            ("null epoch with version", .preHostState, mutated(snapshot: { $0["epoch"] = NSNull(); $0["slots"] = [Any]() })),
            ("negative epoch", .counterOutOfRange, mutated(snapshot: { $0["epoch"] = -1 })),
            ("fractional version", .notInteger, mutated(snapshot: { $0["version"] = 1.5 })),
            ("string version", .notInteger, mutated(snapshot: { $0["version"] = "3" })),
            ("boolean version", .notInteger, mutated(snapshot: { $0["version"] = true })),
            ("content version overflow", .counterOutOfRange, mutated(slot: { $0["content_version"] = 9_007_199_254_740_992 as Int64 })),
            ("token overflow", .counterOutOfRange, mutated(slot: { $0.edit("offer") { $0["token"] = 9_007_199_254_740_992 as Int64 } })),
            ("long handle", .invalidHandle, mutated(slot: { $0["handle"] = String(repeating: "h", count: 65) })),
            ("empty handle", .invalidHandle, mutated(slot: { $0["handle"] = "" })),
            ("non-ASCII handle", .invalidHandle, mutated(slot: { $0["handle"] = "hé" })),
            ("bounded without max", .maxWidthMismatch, mutated(slot: { $0.edit("offer") { $0["max_width"] = NSNull() } })),
            ("unbounded with max", .maxWidthMismatch, mutated(slot: { $0.edit("offer") { $0["kind"] = "unbounded" } })),
            ("negative max", .invalidDimension, mutated(slot: { $0.edit("offer") { $0["max_width"] = -1 } })),
            ("unknown kind", .unknownValue, mutated(slot: { $0.edit("offer") { $0["kind"] = "fixed" } })),
            ("unknown direction", .unknownValue, mutated(slot: { $0.edit("offer") { $0["direction"] = "auto" } })),
            ("unknown height policy", .unknownValue, mutated(slot: { $0.edit("offer") { $0["height_policy"] = "fixed" } })),
            ("string is_enabled", .wrongType, mutated(slot: { $0.edit("context") { $0["is_enabled"] = "true" } })),
            ("numeric string", .wrongType, mutated(slot: { $0.edit("context") { $0.edit("strings") { $0["title"] = 1 } } })),
            ("unknown asset type", .unknownValue, mutated(slot: { $0.edit("context") { $0.edit("assets") { $0["accent"] = ["type": "gradient"] } } })),
            ("color without value", .missingField, mutated(slot: { $0.edit("context") { $0.edit("assets") { $0["accent"] = ["type": "color"] } } })),
            ("wrong event id", .unknownValue, mutated(event: { $0["id"] = "flow_view_did_appear" })),
        ]
        for (label, reason, data) in cases {
            expectRejected(label, reason) { _ = try SlotWire.decode(SlotSetChangedEventV1.self, from: data) }
        }

        let text = try String(decoding: Fixtures.data("event-first-offer.json"), as: UTF8.self)
        expectRejected("NaN binding", .malformed) {
            _ = try SlotWire.decode(SlotSetChangedEventV1.self, from: Data(text.replacingOccurrences(of: "\"rating\": 4", with: "\"rating\": NaN").utf8))
        }
        expectRejected("trailing data", .malformed) {
            _ = try SlotWire.decode(SlotSetChangedEventV1.self, from: Data((text + " {}").utf8))
        }

        let requests: [(String, SlotWireError.Reason, String, any Decodable.Type)] = [
            ("bad send handle", .invalidHandle, #"{"view_id":"v","epoch":1,"handle":"a b","payload":{}}"#, SlotSendRequestV1.self),
            ("fractional send epoch", .notInteger, #"{"view_id":"v","epoch":1.5,"handle":"h","payload":{}}"#, SlotSendRequestV1.self),
            ("send payload not an object", .wrongType, #"{"view_id":"v","epoch":1,"handle":"h","payload":[1]}"#, SlotSendRequestV1.self),
            ("send without payload", .missingField, #"{"view_id":"v","epoch":1,"handle":"h"}"#, SlotSendRequestV1.self),
            ("unknown reason", .unknownValue, #"{"view_id":"v","epoch":1,"handle":"h","reason":"crashed"}"#, SlotSurrenderRequestV1.self),
            ("negative surrender epoch", .counterOutOfRange, #"{"view_id":"v","epoch":-1,"handle":"h","reason":"renderer_failed"}"#, SlotSurrenderRequestV1.self),
            ("foreign method", .unknownValue, #"{"method":"adapty_ui_send_app_message","view_id":"v","subscription_id":"s"}"#, SlotSubscribeRequestV1.self),
            ("unknown status", .unknownValue, #"{"status":"lost"}"#, SlotSendReplyV1.self),
        ]
        for (label, reason, json, type) in requests {
            expectRejected(label, reason) { _ = try SlotWire.decode(type, from: Data(json.utf8)) }
        }
        // `method` may be absent: RN passes it separately.
        #expect(try SlotWire.decode(SlotUnsubscribeRequestV1.self, from: Data(#"{"subscription_id":"s"}"#.utf8)).subscriptionId == "s")
    }

    @Test("Foundation decoding errors map to reasons")
    func decodingErrorsMapToReasons() {
        let context = DecodingError.Context(codingPath: [SlotDynamicKey("snapshot")], debugDescription: "test")
        #expect(SlotWireError(DecodingError.keyNotFound(SlotDynamicKey("epoch"), context)) == SlotWireError(.missingField, "snapshot.epoch"))
        #expect(SlotWireError(DecodingError.typeMismatch(Int64.self, context)).reason == .wrongType)
        #expect(SlotWireError(DecodingError.valueNotFound(Int64.self, context)).reason == .wrongType)
        #expect(SlotWireError(DecodingError.dataCorrupted(context)).reason == .malformed)
    }

    // MARK: - Encoding

    @Test("required-nullable fields are written as explicit JSON null in the serialized string")
    func requiredNullableFieldsAreEncodedAsExplicitNull() throws {
        let noHost = SlotSetV1(viewId: "v1", epoch: nil, version: 0, slots: [])
        #expect(try text(SlotWire.encode(noHost)) == #"{"epoch":null,"slots":[],"version":0,"view_id":"v1"}"#)

        let record = Self.record(
            "h1",
            context: SlotContextV1(
                payload: nil,
                strings: ["title": nil],
                bindings: ["comment": .null],
                assets: ["hero": .missing],
                isEnabled: true
            ),
            offer: nil
        )
        let event = SlotSetChangedEventV1(subscriptionId: "s1", snapshot: SlotSetV1(viewId: "v1", epoch: 1, version: 1, slots: [record]))
        let encoded = try text(SlotWire.encode(event))
        for fragment in [#""offer":null"#, #""payload":null"#, #""title":null"#, #""comment":null"#, #""hero":null"#] {
            #expect(encoded.contains(fragment), "\(fragment) in \(encoded)")
        }
        #expect(!encoded.contains("proposed_height"))

        // The plugin's own reply envelope keeps them as well.
        let reply = AdaptyJsonData.success(SlotSubscribeReplyV1(subscriptionId: "s1", snapshot: noHost)).asAdaptyJsonString
        #expect(reply.contains(#""epoch":null"#), "\(reply)")
        let eventReply = AdaptyJsonData.success(event).asAdaptyJsonString
        #expect(eventReply.contains(#""offer":null"#) && eventReply.contains(#""payload":null"#), "\(eventReply)")
    }

    @Test("the encoder checks the same invariants as the decoder")
    func encoderRejectsInvalidValues() {
        let bounded = SlotOfferV1(token: 1, kind: .bounded, maxWidth: nil, proposedHeight: nil, widthSource: .parent, heightPolicy: .contentAdvisory, direction: .ltr)
        let cases: [(String, SlotWireError.Reason, any Encodable)] = [
            ("duplicate handles", .duplicateHandle, SlotSetV1(viewId: "v", epoch: 1, version: 1, slots: [Self.record("h1"), Self.record("h1")])),
            ("bad handle", .invalidHandle, SlotSetV1(viewId: "v", epoch: 1, version: 1, slots: [Self.record("h:1")])),
            ("null epoch with slots", .preHostState, SlotSetV1(viewId: "v", epoch: nil, version: 0, slots: [Self.record("h1")])),
            ("null epoch with version", .preHostState, SlotSetV1(viewId: "v", epoch: nil, version: 1, slots: [])),
            ("version overflow", .counterOutOfRange, SlotSetV1(viewId: "v", epoch: 1, version: SlotWire.maxCounter + 1, slots: [])),
            ("negative epoch", .counterOutOfRange, SlotSetV1(viewId: "v", epoch: -1, version: 1, slots: [])),
            ("single record: negative content version", .counterOutOfRange, Self.record("h1", contentVersion: -1)),
            ("single record: bad handle", .invalidHandle, Self.record("")),
            ("bounded without max", .maxWidthMismatch, bounded),
            ("infinite max", .invalidDimension, SlotOfferV1(token: 1, kind: .bounded, maxWidth: .infinity, proposedHeight: nil, widthSource: .parent, heightPolicy: .contentAdvisory, direction: .ltr)),
            ("negative proposed height", .invalidDimension, SlotOfferV1(token: 1, kind: .unbounded, maxWidth: nil, proposedHeight: -1, widthSource: .content, heightPolicy: .contentAdvisory, direction: .ltr)),
            ("NaN binding", .nonFiniteNumber, SlotContextV1(payload: nil, strings: [:], bindings: ["x": .number(.nan)], assets: [:], isEnabled: true)),
            ("send with bad handle", .invalidHandle, SlotSendRequestV1(viewId: "v", key: SlotKey(epoch: 1, handle: "a b"), payload: [:])),
            ("surrender with negative epoch", .counterOutOfRange, SlotSurrenderRequestV1(viewId: "v", key: SlotKey(epoch: -1, handle: "h"), reason: .rendererFailed)),
        ]
        for (label, reason, value) in cases {
            expectRejected(label, reason) { _ = try SlotWire.encode(value) }
        }
    }

    @Test("a single record validates on decode too")
    func singleRecordDecodeValidates() throws {
        let slot = try #require((Fixtures.object("event-first-offer.json")["snapshot"] as? [String: Any])?["slots"] as? [Any]).first
        var record = try #require(slot as? [String: Any])
        #expect(try decode(SlotRecordV1.self, record).handle == "h1")
        record["handle"] = "h 1"
        expectRejected("record with bad handle", .invalidHandle) { _ = try decode(SlotRecordV1.self, record) }
    }

    @Test("integral numbers encode without a fraction, -0 as 0")
    func numbersEncodeCanonically() throws {
        let value = SlotJSON.object([
            "a": .number(4),
            "b": .number(0.25),
            "c": .number(9_007_199_254_740_991),
            "d": .number(-0.0),
            "e": .array([.bool(true), .string("x"), .null]),
        ])
        #expect(try text(SlotWire.encode(value)) == #"{"a":4,"b":0.25,"c":9007199254740991,"d":0,"e":[true,"x",null]}"#)

        let decoded = try SlotWire.decode(SlotJSON.self, from: Data(#"{"z":-0.0,"t":true,"one":1}"#.utf8))
        guard case let .object(fields) = decoded, case let .number(zero) = fields["z"] else {
            Issue.record("unexpected \(decoded)")
            return
        }
        #expect(zero == 0 && zero.sign == .plus)
        #expect(fields["t"] == .bool(true))
        #expect(fields["one"] == .number(1))
    }

    @Test("sets order by (epoch, version); a null epoch orders below every epoch")
    func orderingFollowsEpochThenVersion() {
        func set(_ epoch: Int64?, _ version: Int64) -> SlotSetV1 {
            SlotSetV1(viewId: "v", epoch: epoch, version: version, slots: [])
        }
        #expect(set(1, 2).supersedes(set(1, 1)))
        #expect(!set(1, 1).supersedes(set(1, 1)))
        #expect(!set(1, 1).supersedes(set(1, 2)))
        #expect(set(2, 1).supersedes(set(1, 9)))
        #expect(!set(1, 9).supersedes(set(2, 1)))
        #expect(set(0, 0).supersedes(set(nil, 0)))
        #expect(!set(nil, 0).supersedes(set(1, 1)))
        #expect(!set(nil, 0).supersedes(set(nil, 0)))
    }

    // MARK: - Projection

    @Test("the projection carries declared keys only")
    func projectionCarriesDeclaredKeysOnly() throws {
        let source = FakeSource(
            payload: #"{"variant":"compact"}"#,
            strings: ["title": "Reviews", "subtitle": nil],
            bindings: ["rating": 4, "comment": nil],
            assets: ["accent": .color("#334455FF"), "hero": .missing]
        )
        source.undeclaredBindings["secret"] = "x"

        let projected = SlotProjection.context(source)

        #expect(projected == SlotContextV1(
            payload: #"{"variant":"compact"}"#,
            strings: ["title": "Reviews", "subtitle": nil],
            bindings: ["rating": .number(4), "comment": .null],
            assets: ["accent": .color("#334455FF"), "hero": .missing],
            isEnabled: true
        ))
        let wire = try text(SlotWire.encode(projected))
        #expect(!wire.contains("secret"))
        #expect(wire.contains(#""hero":null"#) && wire.contains(#""subtitle":null"#))
    }

    @Test("engine values are deep-copied; non-finite, unknown and too deep values become null")
    func projectionDeepCopiesEngineValues() {
        let tags = NSMutableArray(array: ["a", NSNull()])
        let nested = NSMutableDictionary(dictionary: ["tags": tags, "flag": false])
        var deep: Any = "leaf"
        for _ in 0 ..< 200 { deep = [deep] }
        let cycle = NSMutableArray()
        cycle.add(cycle)
        defer { cycle.removeAllObjects() }
        let source = FakeSource(bindings: [
            "nested": nested,
            "big": Int64.max,
            "nan": Double.nan,
            "infinity": Double.infinity,
            "date": Date(),
            "flag": true,
            "one": 1,
            "negative_zero": -0.0,
            "optionals": [Int?.none, 2] as [Any?],
            "int_keys": [1: "x"] as [AnyHashable: Any],
            "deep": deep,
            "cycle": cycle,
        ])

        let projected = SlotProjection.context(source).bindings
        tags.add("late")
        nested["flag"] = true

        #expect(projected["nested"] == .object(["tags": .array([.string("a"), .null]), "flag": .bool(false)]))
        #expect(projected["big"] == .number(Double(Int64.max)))
        #expect(projected["nan"] == .null)
        #expect(projected["infinity"] == .null)
        #expect(projected["date"] == .null)
        #expect(projected["flag"] == .bool(true))
        #expect(projected["one"] == .number(1))
        if case let .number(zero)? = projected["negative_zero"] { #expect(zero.sign == .plus) } else { Issue.record("negative_zero") }
        #expect(projected["optionals"] == .array([.null, .number(2)]))
        #expect(projected["int_keys"] == .object(["1": .string("x")]))
        #expect(arrayDepth(projected["deep"]) == SlotProjection.maxDepth + 1)
        #expect(projected["cycle"] == .array([.null]))
    }

    @Test("assets project to the wire kinds")
    func assetsProjectToWireKinds() throws {
        let url = try #require(URL(string: "https://example.com/a.png"))
        #expect(SlotProjection.asset(.color(Color(.sRGB, red: 0x33 / 255, green: 0x44 / 255, blue: 0x55 / 255, opacity: 1))) == .color("#334455FF"))
        #expect(SlotProjection.asset(.color(Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 0.5))) == .color("#FF000080"))
        #expect(SlotProjection.asset(.image(.remote(url: url, preview: nil))) == .image(url: "https://example.com/a.png"))
        #expect(SlotProjection.asset(.image(.file(url: URL(fileURLWithPath: "/tmp/a.png")))) == .image(url: "file:///tmp/a.png"))
        #expect(SlotProjection.asset(.image(.uiImage(value: UIImage()))) == .unsupported)
        #expect(SlotProjection.asset(.video(.remote(url: url, preview: nil, resolution: nil))) == .unsupported)
        #expect(SlotProjection.asset(.gradient(.linear(gradient: Gradient(colors: [.red]), startPoint: .top, endPoint: .bottom))) == .unsupported)
        #expect(SlotProjection.asset(.font(AdaptyUIFontAsset(font: .systemFont(ofSize: 12)))) == .unsupported)
        #expect(SlotProjection.asset(.data(AdaptyUIDataAsset(format: "lottie", value: Data()))) == .unsupported)
        #expect(SlotProjection.asset(nil) == .missing)
    }

    @Test("offers project in points; a maximum only for bounded")
    func offerProjectsToLogicalUnits() throws {
        let bounded = Self.offer(token: 7, kind: .bounded, maxWidth: 240, proposedHeight: 40, direction: .rightToLeft)
        #expect(SlotProjection.offer(bounded) == SlotOfferV1(
            token: 7,
            kind: .bounded,
            maxWidth: 240,
            proposedHeight: 40,
            widthSource: .parent,
            heightPolicy: .contentAdvisory,
            direction: .rtl
        ))
        let unbounded = SlotProjection.offer(Self.offer(token: 8, kind: .unbounded, maxWidth: 300, proposedHeight: nil, direction: .leftToRight))
        #expect(unbounded.maxWidth == nil && unbounded.proposedHeight == nil && unbounded.direction == .ltr)
        let encoded = try text(SlotWire.encode(unbounded))
        #expect(encoded.contains(#""max_width":null"#) && !encoded.contains("proposed_height"))
        #expect(SlotProjection.offer(Self.offer(token: 9, kind: .bootstrap, maxWidth: 10, proposedHeight: nil)).maxWidth == nil)
        #expect(SlotProjection.offer(Self.offer(token: 9, kind: .bounded, maxWidth: nil, proposedHeight: nil)).maxWidth == 0)
        #expect(SlotProjection.offer(Self.offer(token: 9, kind: .bounded, maxWidth: -5, proposedHeight: .nan)).maxWidth == 0)
        #expect(SlotProjection.offer(Self.offer(token: 9, kind: .bounded, maxWidth: -5, proposedHeight: .nan)).proposedHeight == nil)
    }

    @Test("a live UIBuilder context projects its declared values")
    func projectionReadsALiveUIBuilderContext() throws {
        let fixture = try LiveContextFixture()
        try fixture.setRating(4)

        let projected = SlotProjection.context(fixture.context(isEnabled: false))
        #expect(projected == SlotContextV1(
            payload: #"{"variant":"compact"}"#,
            // An unknown string id resolves to empty rich text in UIBuilder, so it reads as "", not null.
            strings: ["title": "Reviews", "unknown": ""],
            bindings: ["rating": .number(4), "unset": .null],
            assets: ["accent": .color("#334455FF"), "gone": .missing],
            isEnabled: false
        ))

        let occurrence = SlotOccurrence(handle: "h1", customType: "rating", customId: "hero", context: projected, visibility: Self.visible)
        #expect(!occurrence.updateContext(SlotProjection.context(fixture.context(isEnabled: false))))
        try fixture.setRating(5)
        #expect(occurrence.updateContext(SlotProjection.context(fixture.context(isEnabled: false))))
        #expect(occurrence.contentVersion == 2)
        #expect(occurrence.record.context.bindings["rating"] == .number(5))
        #expect(occurrence.updateContext(SlotProjection.context(fixture.context(isEnabled: true))))
        #expect(occurrence.contentVersion == 3)
    }

    @Test("a cyclic engine value ends at each back-reference; a shared value is copied", .timeLimit(.minutes(1)))
    func cyclicEngineValuesEndAtTheBackReference() throws {
        // x.a = x; x.b = x
        let twoWay = NSMutableDictionary(dictionary: ["v": 1])
        twoWay["a"] = twoWay
        twoWay["b"] = twoWay
        defer { twoWay.removeAllObjects() }
        #expect(SlotProjection.json(twoWay) == .object(["v": .number(1), "a": .null, "b": .null]))

        // A parent-linked tree with three children, two levels deep.
        let root = NSMutableDictionary(dictionary: ["name": "root"])
        let children = NSMutableArray()
        for index in 0 ..< 3 {
            let child = NSMutableDictionary(dictionary: ["name": "c\(index)", "parent": root])
            child["children"] = NSMutableArray(array: (0 ..< 3).map { _ in NSMutableDictionary(dictionary: ["parent": child, "root": root]) })
            children.add(child)
        }
        root["children"] = children
        defer { children.removeAllObjects() }
        let leaf = SlotJSON.object(["parent": .null, "root": .null])
        #expect(SlotProjection.json(root) == .object([
            "name": .string("root"),
            "children": .array((0 ..< 3).map { index in
                .object(["name": .string("c\(index)"), "parent": .null, "children": .array([leaf, leaf, leaf])])
            }),
        ]))

        // The same graphs as JavaScriptCore hands them out (`variableJSONValue` is `toObject()`).
        let js: JSContext = JSContext()
        let jsTwoWay = js.evaluateScript("var x = { v: 1 }; x.a = x; x.b = x; x").toObject()
        #expect(SlotProjection.json(jsTwoWay) == .object(["v": .number(1), "a": .null, "b": .null]))
        let jsTree = js.evaluateScript("""
        var r = { kids: [] };
        for (var i = 0; i < 3; i++) { var k = { up: r, kids: [] }; for (var j = 0; j < 3; j++) k.kids.push({ up: k, top: r }); r.kids.push(k); }
        r
        """).toObject()
        let jsLeaf = SlotJSON.object(["up": .null, "top": .null])
        #expect(SlotProjection.json(jsTree) == .object(["kids": .array(Array(repeating: .object(["up": .null, "kids": .array([jsLeaf, jsLeaf, jsLeaf])]), count: 3))]))

        // A shared, non-cyclic sub-object is copied at both places.
        let shared = NSMutableDictionary(dictionary: ["k": 1])
        #expect(SlotProjection.json(NSDictionary(dictionary: ["l": shared, "r": shared])) == .object(["l": .object(["k": .number(1)]), "r": .object(["k": .number(1)])]))

        // A diamond chain (2^60 paths, no cycle) stops at the node budget: past it every value is a
        // null leaf, at most one per child of an already copied two-child container.
        var diamond: NSDictionary = ["end": true]
        for _ in 0 ..< 60 { diamond = ["l": diamond, "r": diamond] }
        let bounded = SlotProjection.json(diamond)
        #expect((SlotProjection.maxNodes ... 3 * SlotProjection.maxNodes).contains(nodeCount(bounded)))
    }

    // MARK: - Content version

    @Test("a binding change bumps the content version of that occurrence only")
    func bindingChangeBumpsContentVersionOfThatOccurrenceOnly() throws {
        // Two occurrences of the same element, each projecting its own context.
        let sourceA = FakeSource(bindings: ["rating": 4])
        let sourceB = FakeSource(bindings: ["rating": 4])
        let a = SlotOccurrence(handle: "h1", customType: "review_card", customId: "r", context: SlotProjection.context(sourceA), visibility: Self.visible)
        let b = SlotOccurrence(handle: "h2", customType: "review_card", customId: "r", context: SlotProjection.context(sourceB), visibility: Self.visible)
        #expect(a.contentVersion == 1 && b.contentVersion == 1)

        sourceA.bindings["rating"] = 5
        #expect(a.updateContext(SlotProjection.context(sourceA)))
        #expect(!b.updateContext(SlotProjection.context(sourceB)))
        #expect(a.contentVersion == 2 && b.contentVersion == 1)
        #expect(a.record.context.bindings["rating"] == .number(5))
        #expect(b.record.context.bindings["rating"] == .number(4))

        // An equal re-projection (new values object, same values) is not a change.
        #expect(!a.updateContext(SlotProjection.context(sourceA)))
        #expect(a.contentVersion == 2)

        let set = SlotSetV1(viewId: "v1", epoch: 1, version: 2, slots: [a.record, b.record])
        let slots = try #require(parse(SlotWire.encode(set)) as? [String: Any])["slots"] as? [[String: Any]]
        #expect(slots?.map { ($0["content_version"] as? NSNumber)?.int64Value } == [2, 1])
    }

    @Test("offer and visibility changes keep the content version")
    func offerOnlyChangeKeepsContentVersion() {
        let source = FakeSource(bindings: ["rating": 4])
        let occurrence = SlotOccurrence(
            handle: "h1",
            customType: "review_card",
            customId: "r",
            context: SlotProjection.context(source),
            visibility: AdaptySlotVisibility(visible: false, interactive: false)
        )
        #expect(occurrence.record.offer == nil)
        let before = occurrence.record

        let offer = Self.offer(token: 1, kind: .bounded, maxWidth: 240, proposedHeight: nil)
        #expect(occurrence.updateOffer(SlotProjection.offer(offer)))
        #expect(!occurrence.updateOffer(SlotProjection.offer(offer)))
        #expect(occurrence.updateOffer(SlotProjection.offer(Self.offer(token: 2, kind: .bounded, maxWidth: 250, proposedHeight: nil))))
        #expect(occurrence.updateVisibility(Self.visible))
        #expect(!occurrence.updateVisibility(Self.visible))

        let record = occurrence.record
        #expect(record.contentVersion == 1)
        #expect(record.offer?.token == 2)
        #expect(record.offer?.maxWidth == 250)
        #expect(record.visibility == Self.visible)
        // A record is a value: the earlier one is unchanged.
        #expect(before.offer == nil && before.visibility.visible == false)
    }
}

// MARK: - Helpers

private extension SlotWireTests {
    static let visible = AdaptySlotVisibility(visible: true, interactive: true)

    static func record(
        _ handle: String,
        contentVersion: Int64 = 1,
        context: SlotContextV1 = SlotContextV1(payload: "{}", strings: ["title": "T"], bindings: ["rating": .number(4)], assets: [:], isEnabled: true),
        offer: SlotOfferV1? = nil
    ) -> SlotRecordV1 {
        SlotRecordV1(handle: handle, customType: "review_card", customId: "r", contentVersion: contentVersion, context: context, offer: offer, visibility: visible)
    }

    static func offer(
        token: Int64,
        kind: AdaptySlotOfferKind,
        maxWidth: CGFloat?,
        proposedHeight: CGFloat?,
        direction: LayoutDirection = .leftToRight
    ) -> AdaptySlotOffer {
        AdaptySlotOffer(
            token: token,
            kind: kind,
            maxWidthPoints: maxWidth,
            displayScale: 3,
            proposedHeightPoints: proposedHeight,
            widthSource: .parent,
            direction: direction
        )
    }

    func decode<T: Decodable>(_ type: T.Type, _ json: Any) throws -> T {
        try SlotWire.decode(type, from: JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed]))
    }

    func parse(_ data: Data) throws -> Any {
        try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    /// `event-first-offer.json` with its snapshot, event or first slot changed.
    func mutated(
        event: ((inout [String: Any]) -> Void)? = nil,
        snapshot: ((inout [String: Any]) -> Void)? = nil,
        slot: ((inout [String: Any]) -> Void)? = nil
    ) throws -> Data {
        var root = try Fixtures.object("event-first-offer.json")
        root.edit("snapshot") { snapshotObject in
            if let slot, var slots = snapshotObject["slots"] as? [Any], var first = slots.first as? [String: Any] {
                slot(&first)
                slots[0] = first
                snapshotObject["slots"] = slots
            }
            snapshot?(&snapshotObject)
        }
        event?(&root)
        return try JSONSerialization.data(withJSONObject: root)
    }

    func expectRejected(
        _ label: String,
        _ reason: SlotWireError.Reason,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ body: () throws -> Void
    ) {
        do {
            try body()
            Issue.record("\(label): accepted", sourceLocation: sourceLocation)
        } catch let error as SlotWireError {
            #expect(error.reason == reason, "\(label): \(error)", sourceLocation: sourceLocation)
        } catch {
            Issue.record("\(label): not a SlotWireError: \(error)", sourceLocation: sourceLocation)
        }
    }

    func expectJSONEqual(_ expected: Any, _ actual: Any, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(jsonEqual(expected, actual), "\(label)\nexpected: \(expected)\nactual: \(actual)", sourceLocation: sourceLocation)
    }

    func nodeCount(_ value: SlotJSON) -> Int {
        switch value {
        case let .array(items): 1 + items.map(nodeCount).reduce(0, +)
        case let .object(fields): 1 + fields.values.map(nodeCount).reduce(0, +)
        default: 1
        }
    }

    func arrayDepth(_ value: SlotJSON?) -> Int {
        var depth = 0
        var current = value
        while case let .array(items)? = current {
            depth += 1
            current = items.first
        }
        return current == .null ? depth : -1
    }
}

/// Object kinds of the wire: fields outside a kind are additive (dropped from the expectation);
/// `strict` compares everything, including user-keyed maps.
private indirect enum Shape: Sendable {
    case strict
    case object([String: Shape])
    case array(Shape)

    static let offer = Shape.object(["token": .strict, "kind": .strict, "max_width": .strict, "proposed_height": .strict, "width_source": .strict, "height_policy": .strict, "direction": .strict])
    static let context = Shape.object(["payload": .strict, "strings": .strict, "bindings": .strict, "assets": .strict, "is_enabled": .strict])
    static let slot = Shape.object(["handle": .strict, "custom_type": .strict, "custom_id": .strict, "content_version": .strict, "context": context, "offer": offer, "visibility": .object(["visible": .strict, "interactive": .strict])])
    static let snapshot = Shape.object(["view_id": .strict, "epoch": .strict, "version": .strict, "slots": .array(slot)])
    static let event = Shape.object(["id": .strict, "subscription_id": .strict, "snapshot": snapshot])
    static let subscribeResponse = Shape.object(["success": .object(["subscription_id": .strict, "snapshot": snapshot])])
}

/// Drops additive fields, and an explicit null of the optional `proposed_height`.
private func strip(_ value: Any, _ shape: Shape) -> Any {
    switch shape {
    case .strict:
        return value
    case let .array(item):
        return (value as? [Any])?.map { strip($0, item) } ?? value
    case let .object(fields):
        guard let object = value as? [String: Any] else { return value }
        var result = [String: Any]()
        for (key, field) in fields {
            guard let item = object[key] else { continue }
            if key == "proposed_height", item is NSNull { continue }
            result[key] = strip(item, field)
        }
        return result
    }
}

private func isBool(_ number: NSNumber) -> Bool {
    CFGetTypeID(number) == CFBooleanGetTypeID()
}

/// JSON equality with numeric comparison of numbers.
private func jsonEqual(_ lhs: Any, _ rhs: Any) -> Bool {
    switch (lhs, rhs) {
    case (is NSNull, is NSNull):
        return true
    case let (l as NSNumber, r as NSNumber):
        return isBool(l) == isBool(r) && l.compare(r) == .orderedSame
    case let (l as String, r as String):
        return l == r
    case let (l as [Any], r as [Any]):
        return l.count == r.count && zip(l, r).allSatisfy(jsonEqual)
    case let (l as [String: Any], r as [String: Any]):
        return Set(l.keys) == Set(r.keys) && l.allSatisfy { key, value in r[key].map { jsonEqual(value, $0) } ?? false }
    default:
        return false
    }
}

private extension [String: Any] {
    mutating func edit(_ key: String, _ change: (inout [String: Any]) -> Void) {
        var nested = self[key] as? [String: Any] ?? [:]
        change(&nested)
        self[key] = nested
    }
}

private enum Fixtures {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/custom-elements-v1", isDirectory: true)

    static func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    static func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".json") }.sorted()
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: url(name))
    }

    static func object(_ name: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data(name)) as? [String: Any])
    }

    static func request(_ name: String) throws -> Any {
        try #require(object(name)["request"])
    }

    static func success(_ name: String) throws -> Any {
        try #require((object(name)["response"] as? [String: Any])?["success"])
    }
}

@MainActor
private final class FakeSource: SlotContextSource {
    let payloadString: String?
    var isEnabled: Bool
    var strings: [String: String?]
    var bindings: [String: Any?]
    var assets: [String: SlotAssetV1]
    var undeclaredBindings: [String: Any?] = [:]

    init(
        payload: String? = nil,
        isEnabled: Bool = true,
        strings: [String: String?] = [:],
        bindings: [String: Any?] = [:],
        assets: [String: SlotAssetV1] = [:]
    ) {
        payloadString = payload
        self.isEnabled = isEnabled
        self.strings = strings
        self.bindings = bindings
        self.assets = assets
    }

    var stringKeys: [String] { Array(strings.keys) }
    var bindingKeys: [String] { Array(bindings.keys) }
    var assetKeys: [String] { Array(assets.keys) }
    func string(_ key: String) -> String? { strings[key] ?? nil }
    func binding(_ key: String) -> Any? { (bindings[key] ?? undeclaredBindings[key]) ?? nil }
    func asset(_ key: String) -> SlotAssetV1 { assets[key] ?? .missing }
}

/// A flow configuration with one custom element: a payload, a set and an unset binding,
/// an inline color and an unknown asset id.
@MainActor
private struct LiveContextFixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let element: VC.CustomElement
    let screen: VS.ScreenInstance

    private static let rating = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)
    private static let unset = VC.Variable(path: ["never_set"], setter: nil, scope: .global, converter: nil)

    init() throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": { "type": "custom", "custom_id": "hero", "custom_type": "rating" }
                }
              },
              "localizations": [{ "id": "en", "strings": [{ "id": "title", "value": ["Reviews"] }] }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "slot-wire-test",
            withLocaleId: "en",
            envoriment: .slotWireTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "slot-wire-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil
        )
        element = VC.CustomElement(
            id: "hero",
            type: "rating",
            assets: [
                "accent": .color(VC.Color(customId: nil, data: 0x3344_55FF)),
                "gone": .assetId("no_such_asset"),
            ],
            strings: [
                "title": .stringId("title", nil),
                "unknown": .stringId("no_such_string", nil),
            ],
            bindings: ["rating": Self.rating, "unset": Self.unset],
            payload: #"{"variant":"compact"}"#,
            fallback: nil
        )
        let mainScreen = try #require(viewConfiguration.screens["main"])
        screen = VS.ScreenInstance(
            id: "screen-instance",
            navigatorId: "root",
            configuration: mainScreen,
            contextPath: ["Screens", "main"]
        )
    }

    func setRating(_ value: Double) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(
            variable: Self.rating,
            value: value,
            screenInstance: screen
        )
    }

    func context(isEnabled: Bool) -> AdaptyUICustomElementContext {
        AdaptyUICustomElementContext(
            element: element,
            screen: screen,
            colorScheme: .light,
            showsDebugPlaceholders: false,
            isEnabled: isEnabled,
            stateRevision: configuration.stateViewModel.stateRevision,
            assetsViewModel: configuration.assetsViewModel,
            stateViewModel: configuration.stateViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel
        )
    }
}

private extension VC.EnvironmentConstants {
    static let slotWireTest = Self(
        sdkVersion: "test",
        osName: "test",
        osVersion: "test",
        deviceModel: "test",
        appBundleId: nil,
        appVersion: nil,
        appBuild: nil,
        appCurrentLocale: nil,
        userLocales: [],
        userUses24HourClock: true,
        flow: .init(
            placementId: "test",
            variationId: "test",
            variationName: nil,
            abTestName: "test",
            name: "test",
            products: []
        )
    )
}

#endif
