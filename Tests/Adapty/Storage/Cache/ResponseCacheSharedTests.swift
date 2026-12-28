//
//  ResponseCacheSharedTests.swift
//  AdaptyTests
//
//  Created by Aleksei Valiano on 18.05.2026.
//

#if canImport(Testing)

@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("shared cache")
    struct SharedCacheTests {
        private let sharedKey = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "vc-1")
        private let payload = TestPayload(id: "x", value: 1)

        @Test func write_and_read_shared_entry() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: sharedKey, dataVersion: 0) { _, _ in true }

            let value: TestPayload? = await Cache.read(
                sharedKey,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == payload)
        }

        @Test func touch_shared_entry_updates_lastAccessedAt() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            _ = try await Cache.write(payload.encoded(), key: sharedKey, dataVersion: 0) { _, _ in true }
            let before = await readMetaFromDisk(for: sharedKey)?.lastAccessedAt

            try await Task.sleep(duration: .milliseconds(10))

            let touched = await Cache.touch(sharedKey) { _ in true }
            #expect(touched)

            let after = await readMetaFromDisk(for: sharedKey)?.lastAccessedAt
            if let before, let after {
                #expect(after > before)
            }
        }

        @Test func shared_directory_resolves_to_shared_folder() async {
            _ = await prepareCacheTest()
            let dir = await Cache.directory(for: .shared)
            let root = await Cache.rootDirectory
            #expect(dir.lastPathComponent == "shared")
            #expect(dir.deletingLastPathComponent().path == root.path)
            cleanupCacheTest(root)
        }

        @Test
        @StorageActor
        func cache_root_separates_mac_apps_by_bundle_id() throws {
            let previous = Cache.rootDirectory
            let caches = prepareCacheTest()
            defer {
                Cache.rootDirectory = previous
                cleanupCacheTest(caches)
            }

            let legacy = Cache.rootDirectory(in: caches, bundleIdentifier: nil)
            let photo = Cache.rootDirectory(in: caches, bundleIdentifier: "com.example.photo")
            let music = Cache.rootDirectory(in: caches, bundleIdentifier: "com.example.music")
            #expect(legacy.path == "\(caches.path)/sdk.adapty.io")
            #expect(Cache.rootDirectory(in: caches, bundleIdentifier: "") == legacy)

            #if os(macOS)
            #expect(photo.path == "\(caches.path)/com.example.photo/sdk.adapty.io")
            #expect(music.path == "\(caches.path)/com.example.music/sdk.adapty.io")
            let key = Cache.ItemKey(scope: .shared, itemType: .flowVariants, itemId: "onboarding")
            Cache.rootDirectory = legacy
            try Cache.write(Data("legacy".utf8), key: key, dataVersion: 100)
            Cache.rootDirectory = photo
            #expect(Cache.read(key) == nil)
            try Cache.write(Data("photo".utf8), key: key, dataVersion: 100)
            Cache.rootDirectory = music
            #expect(Cache.read(key) == nil)
            try Cache.write(Data("music".utf8), key: key, dataVersion: 100)
            Cache.removeAll()
            Cache.rootDirectory = photo
            #expect(Cache.read(key) == Data("photo".utf8))
            Cache.rootDirectory = legacy
            #expect(Cache.read(key) == Data("legacy".utf8))
            #else
            #expect(photo == legacy)
            #expect(music == legacy)
            #endif
        }

        @Test(arguments: [Cache.ItemType.flowVariants, .onboardingVariants])
        @StorageActor
        func same_placement_keeps_independent_entries_for_segments_eligibility_and_default(itemType: Cache.ItemType) throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let a = "segment-" + "A".sha256.hexString
            let b = "segment-" + "B".sha256.hexString
            let x = "X".sha256.hexString
            let entries: [(Cache.ItemKey.Scope, String, String, Int)] = [
                (.segment("A", eligible: true), a, x + "-eligible", 200),
                (.segment("A", eligible: false), a, x, 150),
                (.segment("B", eligible: true), b, x + "-eligible", 100),
                (.segment("B", eligible: false), b, x, 50),
                (.shared, "shared", x, 10),
            ]
            for (scope, folder, filename, version) in entries {
                let key = Cache.ItemKey(scope: scope, itemType: itemType, itemId: "X")
                let path = "\(root.path)/\(folder)/\(itemType.rawValue)/\(filename)"
                #expect(key.metaFileURL.path == path + ".meta")
                #expect(key.dataFileURL.path == path + ".data")
                let body = Data(String(version).utf8)
                let result = try Cache.writeOrRead(body, key: key, dataVersion: version, accept: { new, existing in
                    new.dataVersion >= existing.dataVersion
                })
                #expect(result == body)
            }

            for (scope, _, _, version) in entries {
                let key = Cache.ItemKey(scope: scope, itemType: itemType, itemId: "X")
                #expect(readMetaFromDisk(for: key)?.dataVersion == version)
                #expect(Cache.read(key) == Data(String(version).utf8))
            }
        }

        @Test func writeOrRead_with_shared_key() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let result = try await Cache.writeOrRead(
                payload.encoded(),
                key: sharedKey,
                dataVersion: 0,
                decode: TestPayload.decode(_:_:)
            )
            #expect(result == payload)

            let cached: TestPayload? = await Cache.read(
                sharedKey,
                decode: TestPayload.decode(_:_:)
            )
            #expect(cached == payload)
        }
    }
}
#endif

