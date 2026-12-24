//
//  ResponseCacheCompactInvalidationTests.swift
//  AdaptyTests
//
//  Created by Aleksei Valiano on 12.05.2026.
//

#if canImport(Testing)

@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("cleanup() + remove*")
    struct CompactInvalidationTests {
        private let payload = TestPayload(id: "x", value: 1)

        // MARK: - remove

        @Test func remove_deletes_pair() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "obj1")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            var files = await filesExist(for: key)
            #expect(files.meta && files.body)

            await removeCacheItem(for: key)

            files = await filesExist(for: key)
            #expect(!files.meta && !files.body)
        }

        @Test func removeObject_deletes_only_target() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let k1 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            let k2 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "b")
            _ = try await Cache.write(payload.encoded(), key: k1, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(payload.encoded(), key: k2, dataVersion: 0) { _, _ in true }

            await removeCacheItem(for: k1)

            let f1 = await filesExist(for: k1)
            let f2 = await filesExist(for: k2)
            #expect(!f1.meta && !f1.body)
            #expect(f2.meta && f2.body)
        }

        @Test @StorageActor
        func removeOtherSegments_keeps_both_eligibilities_and_all_shared_entries() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let body = try payload.encoded()
            var retained = Cache.ItemType.allCases.map { Cache.ItemKey(scope: .shared, itemType: $0, itemId: "X") }
            for type in [Cache.ItemType.flowVariants, .onboardingVariants] {
                for eligible in [false, true] {
                    retained.append(.init(scope: .segment("B", eligible: eligible), itemType: type, itemId: "X"))
                }
            }
            for key in retained {
                try Cache.write(body, key: key, dataVersion: 1)
            }
            let a = Cache.ItemKey(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "X")
            let c = Cache.ItemKey(scope: .segment("C", eligible: false), itemType: .onboardingVariants, itemId: "X")
            try Cache.write(body, key: a, dataVersion: 2)
            try Cache.write(body, key: c, dataVersion: 3)

            Cache.removeOtherSegments("B")

            for scope in [a.scope, c.scope] {
                #expect(!FileManager.default.fileExists(atPath: Cache.directory(for: scope).path))
            }
            for key in retained {
                #expect(Cache.read(key) == body)
            }
        }

        @Test @StorageActor
        func removeOtherSegments_only_removes_segment_directories_when_current_is_missing() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let fm = FileManager.default
            Cache.removeOtherSegments("B")
            #expect(!fm.fileExists(atPath: root.path))

            let old = root.appendingPathComponent(Cache.segmentDirectoryName("A"))
            let unrelated = root.appendingPathComponent("segment-backup")
            let file = root.appendingPathComponent(Cache.segmentDirectoryName("C"))
            try fm.createDirectory(at: old, withIntermediateDirectories: true)
            try fm.createDirectory(at: unrelated, withIntermediateDirectories: true)
            try Data().write(to: file)

            Cache.removeOtherSegments("B")

            #expect(!fm.fileExists(atPath: old.path))
            #expect(fm.fileExists(atPath: unrelated.path))
            #expect(fm.fileExists(atPath: file.path))
        }

        @Test func removeAll_deletes_root() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            let rootExistsBefore = FileManager.default.fileExists(atPath: root.path)
            #expect(rootExistsBefore)

            await Cache.removeAll()

            let rootExistsAfter = FileManager.default.fileExists(atPath: root.path)
            #expect(!rootExistsAfter)
        }

        @Test func write_after_removeAll_recreates_directory_and_excludes_from_backup() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            await Cache.removeAll()

            // A write after removeAll must succeed.
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            let files = await filesExist(for: key)
            #expect(files.meta && files.body)

            // Verify isExcludedFromBackup was set on the recreated rootDirectory.
            // The attribute is readable on both iOS and macOS (the behavioral effect
            // is iOS-only, but the resource value is honored cross-platform).
            let rootURL = await Cache.rootDirectory
            let values = try rootURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
        }

        // MARK: - cleanup()

        @Test func cleanup_noop_when_root_missing() async {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }
            // root not created yet (no writes). cleanup must not crash.
            await Cache.cleanup()
            #expect(!FileManager.default.fileExists(atPath: root.path))
        }

        @Test @StorageActor
        func cleanup_drops_profile_directories_without_migrating_and_preserves_shared_layout() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let fm = FileManager.default
            let body = try payload.encoded()
            let profiles = [("P1", "flow_variants"), ("P2", "onboarding_variants")]
            for (profile, type) in profiles {
                let variants = root.appendingPathComponent(profile.sha256.hexString).appendingPathComponent(type)
                try fm.createDirectory(at: variants, withIntermediateDirectories: true)
                let file = variants.appendingPathComponent("X".sha256.hexString)
                let meta = """
                {"profile":"\(profile)","segment_id":"A","type":"\(type)","id":"X","format":1,
                 "version":200,"size":\(body.count),"stored_at":1700000000,"last_accessed_at":1700000100}
                """
                try Data(meta.utf8).write(to: file.appendingPathExtension("meta"))
                try body.write(to: file.appendingPathExtension("data"))
            }

            let layout = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "L")
            let layoutDir = root.appendingPathComponent("shared/flow_layout")
            try fm.createDirectory(at: layoutDir, withIntermediateDirectories: true)
            let layoutFile = layoutDir.appendingPathComponent("L".sha256.hexString)
            let layoutMeta = """
            {"type":"flow_layout","id":"L","format":1,"version":7,"size":\(body.count),
             "stored_at":1700000000,"last_accessed_at":1700000100}
            """
            try Data(layoutMeta.utf8).write(to: layoutFile.appendingPathExtension("meta"))
            try body.write(to: layoutFile.appendingPathExtension("data"))

            Cache.cleanup()

            for (profile, _) in profiles {
                let directory = root.appendingPathComponent(profile.sha256.hexString)
                #expect(!fm.fileExists(atPath: directory.path))
            }
            #expect(collectAllMeta().map(\.key) == [layout])
            #expect(Cache.read(layout) == body)
        }

        @Test @StorageActor
        func cleanup_never_pairs_files_with_different_eligibility() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let plain = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "X")
            let eligible = Cache.ItemKey(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "X")
            try Cache.write(payload.encoded(), key: plain, dataVersion: 1)
            try Cache.write(payload.encoded(), key: eligible, dataVersion: 2)
            removeBodyOnly(for: plain)
            removeMetaOnly(for: eligible)
            #expect(filesExist(for: plain) == (true, false))
            #expect(filesExist(for: eligible) == (false, true))

            Cache.cleanup()

            #expect(filesExist(for: plain) == (false, false))
            #expect(filesExist(for: eligible) == (false, false))
        }

        @Test func cleanup_removes_orphan_meta() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            await removeBodyOnly(for: key)

            await Cache.cleanup()

            let files = await filesExist(for: key)
            #expect(!files.meta && !files.body)
        }

        @Test func cleanup_removes_orphan_body() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }
            await removeMetaOnly(for: key)

            await Cache.cleanup()

            let files = await filesExist(for: key)
            #expect(!files.meta && !files.body)
        }

        @Test func cleanup_keeps_valid_pair_intact() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            await Cache.cleanup()

            let files = await filesExist(for: key)
            #expect(files.meta && files.body)

            // And the entry is still readable.
            let value: TestPayload? = await Cache.read(
                key,
                decode: TestPayload.decode(_:_:)
            )
            #expect(value == payload)
        }

        @Test func cleanup_removes_body_written_without_meta() async throws {
            // Crash between body-write and meta-write: body on disk, meta never created.
            // Distinct from cleanup_removes_orphan_body (which removes meta after a full write).
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            try await writeRawBody(payload.encoded(), for: key)

            await Cache.cleanup()
            let files = await filesExist(for: key)
            #expect(!files.body)
        }

        @Test func cleanup_keeps_other_segment_directories() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let kCurrent = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            let kOther = Cache.ItemKey(scope: .segment("B", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: kCurrent, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(payload.encoded(), key: kOther, dataVersion: 0) { _, _ in true }

            await Cache.cleanup()

            let current = await filesExist(for: kCurrent)
            let other = await filesExist(for: kOther)
            #expect(current.meta && current.body)
            #expect(other.meta && other.body)
        }

        @Test func cleanup_handles_shared_directory() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            // Valid shared entry + orphan body in shared + stray unknown dir in shared.
            let validShared = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "ok")
            let orphanShared = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "orphan")
            _ = try await Cache.write(payload.encoded(), key: validShared, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(payload.encoded(), key: orphanShared, dataVersion: 0) { _, _ in true }
            await removeMetaOnly(for: orphanShared)

            let sharedDir = await Cache.directory(for: .shared)
            let strayDir = sharedDir.appendingPathComponent("legacy_v0", isDirectory: true)
            try FileManager.default.createDirectory(at: strayDir, withIntermediateDirectories: true)
            try Data("stale".utf8).write(to: strayDir.appendingPathComponent("foo.data"))

            await Cache.cleanup()

            let validFiles = await filesExist(for: validShared)
            let orphanFiles = await filesExist(for: orphanShared)
            #expect(validFiles.meta && validFiles.body, "valid shared entry must survive")
            #expect(!orphanFiles.body, "orphan body in shared must be removed")
            #expect(!FileManager.default.fileExists(atPath: strayDir.path),
                    "unknown item-type dir inside shared/ must be removed")
        }

        @Test func cleanup_ignores_stray_file_at_root_level() async throws {
            // A non-directory entry directly inside rootDirectory must not crash cleanup.
            // Current behavior: such files are left in place (cleanup only walks
            // into subdirectories). This test documents that contract.
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: key, dataVersion: 0) { _, _ in true }

            let strayFile = root.appendingPathComponent("README.txt")
            try Data("noise".utf8).write(to: strayFile)

            await Cache.cleanup()

            let files = await filesExist(for: key)
            #expect(files.meta && files.body)
            #expect(FileManager.default.fileExists(atPath: strayFile.path))
        }

        @Test func cleanup_removes_unknown_item_type_directories_in_all_segments() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let k1 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            let k2 = Cache.ItemKey(scope: .segment("B", eligible: false), itemType: .flowVariants, itemId: "a")
            _ = try await Cache.write(payload.encoded(), key: k1, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(payload.encoded(), key: k2, dataVersion: 0) { _, _ in true }

            // Plant unknown ItemType directories in both segments.
            let segmentDir1 = await Cache.directory(for: k1.scope)
            let segmentDir2 = await Cache.directory(for: k2.scope)
            let strayDir1 = segmentDir1.appendingPathComponent("legacy_v0", isDirectory: true)
            let strayDir2 = segmentDir2.appendingPathComponent("legacy_v0", isDirectory: true)
            try FileManager.default.createDirectory(at: strayDir1, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: strayDir2, withIntermediateDirectories: true)
            try Data("stale".utf8).write(to: strayDir1.appendingPathComponent("foo.data"))
            try Data("stale".utf8).write(to: strayDir2.appendingPathComponent("foo.data"))

            await Cache.cleanup()

            // Valid entries survived; both foreign directories removed.
            let f1 = await filesExist(for: k1)
            let f2 = await filesExist(for: k2)
            #expect(f1.meta && f1.body)
            #expect(f2.meta && f2.body)
            #expect(!FileManager.default.fileExists(atPath: strayDir1.path))
            #expect(!FileManager.default.fileExists(atPath: strayDir2.path))
        }
    }
}
#endif

