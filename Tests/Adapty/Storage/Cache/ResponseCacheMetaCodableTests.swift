//
//  ResponseCacheMetaCodableTests.swift
//  AdaptyTests
//
//  Created by Aleksei Valiano on 18.05.2026.
//

#if canImport(Testing)

@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("Meta codable + backwards-compat")
    struct MetaCodableTests {
        @Test func item_key_description_matches_log_format() {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let sharedKey = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "layout1")

            #expect(key.description == "segment-A\\flow_variants\\<obj1>")
            #expect(sharedKey.description == "flow_layout\\<layout1>")
        }

        @Test func meta_description_matches_log_format() {
            let meta = Cache.Meta(
                key: .init(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "obj1"),
                size: 42,
                locale: "en",
                dataVersion: 7,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            #expect(meta.description == "segment-A\\flow_variants\\<obj1>-eligible, dataVersion: 7, locale: en, [schema: 2]")
        }

        @Test func decode_existing_shared_layout() throws {
            let json = """
            {
                "type": "flow_layout",
                "id": "vc-123",
                "format": 1,
                "version": 0,
                "size": 42,
                "stored_at": 1700000000.0,
                "last_accessed_at": 1700000100.0
            }
            """.data(using: .utf8)!

            let meta = try JSONDecoder().decode(Cache.Meta.self, from: json)
            #expect(meta.key.scope == .shared)
            #expect(meta.schemaVersion == 1)
            #expect(meta.key.itemType == .flowLayout)
            #expect(meta.key.itemId == "vc-123")
        }

        @Test(arguments: [Cache.ItemType.flowVariants, .onboardingVariants], [
            Cache.ItemKey.Scope.segment("A", eligible: true), .segment("A", eligible: false), .shared,
        ])
        func placement_meta_roundtrip(itemType: Cache.ItemType, scope: Cache.ItemKey.Scope) throws {
            let key = Cache.ItemKey(scope: scope, itemType: itemType, itemId: "obj1")
            let meta = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let encoded = try JSONEncoder().encode(meta)
            let dict = try #require(Json(data: encoded).deserilized as? [String: Any])
            #expect(dict["format"] as? Int == 2)
            #expect(dict["profile"] == nil)
            if case .segment(_, eligible: true) = scope {
                #expect(dict["eligible_cross_ab"] as? Bool == true)
            } else {
                #expect(dict["eligible_cross_ab"] == nil)
            }
            if scope == .shared {
                #expect(dict["segment_id"] == nil)
            } else {
                #expect(dict["segment_id"] as? String == "A")
            }
            let decoded = try JSONDecoder().decode(Cache.Meta.self, from: encoded)
            #expect(decoded.key == key)
            #expect(decoded.schemaVersion == 2)
        }

        @Test(arguments: [Cache.ItemType.flow, .onboarding, .flowLayout])
        func shared_variations_and_layout_keep_original_format(itemType: Cache.ItemType) throws {
            let key = Cache.ItemKey(scope: .shared, itemType: itemType, itemId: "vc-123")
            let meta = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let dict = try #require(Json.encode(meta).deserilized as? [String: Any])
            #expect(dict["profile"] == nil)
            #expect(dict["segment_id"] == nil)
            #expect(dict["eligible_cross_ab"] == nil)
            #expect(dict["format"] as? Int == 1)
        }

        @Test func roundtrip_preserves_shared_scope() throws {
            let key = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "vc-1")
            let original = Cache.Meta(
                key: key,
                size: 10,
                locale: "en",
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let encoded = try JSONEncoder().encode(original)
            let decoded = try JSONDecoder().decode(Cache.Meta.self, from: encoded)

            #expect(decoded.key.scope == .shared)
            #expect(decoded.key.itemType == .flowLayout)
            #expect(decoded.key.itemId == "vc-1")
            #expect(decoded.locale == "en")
        }

        @Test func encode_meta_with_nil_locale_omits_locale_key() throws {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let meta = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let dict = try #require(Json.encode(meta).deserilized as? [String: Any])
            #expect(dict["locale"] == nil)
        }

        @Test func roundtrip_preserves_nil_locale() throws {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let original = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let encoded = try JSONEncoder().encode(original)
            let decoded = try JSONDecoder().decode(Cache.Meta.self, from: encoded)

            #expect(decoded.locale == nil)
        }

        // MARK: - dataVersion

        @Test func encode_meta_with_dataVersion_includes_version_key() throws {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let meta = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 42,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let json = try Json.encode(meta)
            let version = try #require(json.deserilized(jsonPath: "/version") as? Int)
            #expect(version == 42)
        }

        @Test func encode_meta_with_zero_dataVersion_writes_zero() throws {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let meta = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let json = try Json.encode(meta)
            let version = try #require(json.deserilized(jsonPath: "/version") as? Int)
            #expect(version == 0)
        }

        @Test func roundtrip_preserves_dataVersion() throws {
            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            let original = Cache.Meta(
                key: key,
                size: 10,
                locale: nil,
                dataVersion: 1_234_567_890,
                storedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastAccessedAt: Date(timeIntervalSince1970: 1_700_000_100)
            )

            let encoded = try JSONEncoder().encode(original)
            let decoded = try JSONDecoder().decode(Cache.Meta.self, from: encoded)

            #expect(decoded.dataVersion == 1_234_567_890)
        }

        @Test func decode_meta_missing_version_field_throws() throws {
            // dataVersion is required — missing key must fail decode (self-heal trigger).
            let json = """
            {
                "type": "flow",
                "id": "obj1",
                "format": 1,
                "size": 42,
                "stored_at": 1700000000.0,
                "last_accessed_at": 1700000100.0
            }
            """.data(using: .utf8)!

            #expect(throws: (any Error).self) {
                _ = try JSONDecoder().decode(Cache.Meta.self, from: json)
            }
        }
    }
}
#endif
