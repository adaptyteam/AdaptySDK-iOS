//
//  ResponseCacheSelfHealTests.swift
//  AdaptyTests
//
//  Created by Aleksei Valiano on 12.05.2026.
//

#if canImport(Testing)

@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("self-heal + schemaVersion")
    struct SelfHealTests {
        private let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
        private let eligibleKey = Cache.ItemKey(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "obj1")
        private let payload = TestPayload(id: "x", value: 42)

        @Test func corrupt_meta_json_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            try await Cache.write(payload.encoded(), key: eligibleKey, dataVersion: 1)
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            // Overwrite .meta with garbage.
            try await writeRawMeta(Data("{ not json".utf8), for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
            #expect(await Cache.read(eligibleKey, decode: TestPayload.decode(_:_:)) == payload)
        }

        @Test func mismatched_segment_in_meta_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            // Construct meta with a different segment, but write it under the original key's URL.
            let badKey = Cache.ItemKey(scope: .segment("B", eligible: false), itemType: key.itemType, itemId: key.itemId)
            let bad = Cache.Meta(
                key: badKey,
                size: 100,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(),
                lastAccessedAt: Date()
            )
            try await overwriteMeta(bad, for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }

        @Test func mismatched_shared_vs_segment_scope_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            // Shared metadata in a segment directory.
            let badKey = Cache.ItemKey(scope: .shared, itemType: key.itemType, itemId: key.itemId)
            let bad = Cache.Meta(
                key: badKey,
                size: 100,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(),
                lastAccessedAt: Date()
            )
            try await overwriteMeta(bad, for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }

        @Test func mismatched_itemType_in_meta_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            // Meta declares a different itemType than the key requests.
            let badKey = Cache.ItemKey(scope: key.scope, itemType: .onboardingVariants, itemId: key.itemId)
            let bad = Cache.Meta(
                key: badKey,
                size: 100,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(),
                lastAccessedAt: Date()
            )
            try await overwriteMeta(bad, for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }

        @Test func mismatched_itemId_in_meta_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            // Meta declares a different itemId than the key requests.
            let badKey = Cache.ItemKey(scope: key.scope, itemType: key.itemType, itemId: "different-id")
            let bad = Cache.Meta(
                key: badKey,
                size: 100,
                locale: nil,
                dataVersion: 0,
                storedAt: Date(),
                lastAccessedAt: Date()
            )
            try await overwriteMeta(bad, for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }

        @Test func missing_body_with_meta_present_causes_self_heal() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            try await Cache.write(payload.encoded(), key: eligibleKey, dataVersion: 1)
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            await removeBodyOnly(for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
            #expect(await Cache.read(eligibleKey, decode: TestPayload.decode(_:_:)) == payload)
        }

        @Test func missing_meta_with_body_present_is_cache_miss() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            await removeMetaOnly(for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            // Cache miss: meta is definitely gone. Orphan body remains — that's cleanup()'s job.
        }

        @Test(arguments: [1, 99])
        func wrong_schemaVersion_in_meta_causes_self_heal(format: Int) async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            try await overwriteMetaSchemaVersion(format, for: key)

            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == nil)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }

        @Test func bump_schemaVersion_one_type_does_not_affect_others() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let flowKey = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "f1")
            let onbKey = Cache.ItemKey(scope: .shared, itemType: .onboarding, itemId: "o1")
            let flowPayload = TestPayload(id: "flow", value: 1)
            let onbPayload = TestPayload(id: "onb", value: 2)

            _ = try await Cache.write(flowPayload.encoded(), key: flowKey, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(onbPayload.encoded(), key: onbKey, dataVersion: 0) { _, _ in true }

            // Simulate a schema bump for flow: rewrite schemaVersion in meta to an outdated value.
            try await overwriteMetaSchemaVersion(0, for: flowKey)

            // Read flow → self-heal (schemaVersion does not match itemType.schemaVersion).
            let f: TestPayload? = await Cache.read(
                flowKey,
                decode: TestPayload.decode(_:_:)
            )
            #expect(f == nil)

            // Onboarding is untouched — reads normally.
            let o: TestPayload? = await Cache.read(
                onbKey,
                decode: TestPayload.decode(_:_:)
            )
            #expect(o == onbPayload)
        }

        @Test func touch_on_corrupted_meta_returns_false_and_self_heals() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            try await writeRawMeta(Data("not-json".utf8), for: key)

            let touched = await Cache.touch(key) { _ in true }
            #expect(!touched)

            let files = await filesExist(for: key)
            #expect(!files.meta)
            #expect(!files.body)
        }
    }
}

#endif

