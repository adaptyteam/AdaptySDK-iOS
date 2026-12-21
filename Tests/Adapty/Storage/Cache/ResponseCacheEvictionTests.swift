//
//  ResponseCacheEvictionTests.swift
//  AdaptyTests
//
//  Created by Aleksei Valiano on 12.05.2026.
//

#if canImport(Testing)

@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("eviction + grace")
    struct EvictionTests {
        /// Writes an entry with arbitrary storedAt/lastAccessedAt and a body of known size.
        /// Returns the key for later inspection.
        @StorageActor
        private func putEntry(
            itemId: String,
            eligible: Bool = false,
            bodySize: Int,
            storedAt: Date,
            lastAccessedAt: Date
        ) throws -> Cache.ItemKey {
            let key = Cache.ItemKey(scope: .segment("A", eligible: eligible), itemType: .flowVariants, itemId: itemId)
            // Seed without triggering eviction or allocating a 40 MiB buffer.
            try writeRawBody(Data(), for: key)
            let file = try FileHandle(forWritingTo: key.dataFileURL)
            try file.truncate(atOffset: UInt64(bodySize))
            try file.close()
            try Cache.Meta(
                key: key,
                size: bodySize,
                locale: nil,
                dataVersion: 0,
                storedAt: storedAt,
                lastAccessedAt: lastAccessedAt
            ).write()
            resetCacheCounters()
            return key
        }

        @Test @StorageActor
        func scan_preserves_existing_utf8_cache_paths() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }
            Cache.rootDirectory = root.appendingPathComponent("кэш 100% #1", isDirectory: true)

            let key = Cache.ItemKey(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "X/кофе")
            let body = Data([1, 2])
            try Cache.write(body, key: key, dataVersion: 1)

            // Fixed digest so a change to both the writer and the scanner cannot mask a format change.
            let hash = "27ce4ed15ba685095919efcbc0c36de5f60b5952f5c2d9b5cdf25ae0d595db89"
            #expect(key.metaFileURL.path == "\(key.directory.path)/\(hash)-eligible.meta")

            resetCacheCounters()
            Cache.fileManager.enforceCacheSizeLimit()
            #expect(Cache.totalBytesUpperBound == body.count)
            #expect(Cache.read(key) == body)
        }

        @Test @StorageActor
        func scan_keeps_entries_unused_for_over_90_days_when_cache_is_under_limit() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let old = Date(timeIntervalSinceNow: -91 * 86_400)
            let expired = try putEntry(itemId: "X", bodySize: 4, storedAt: old, lastAccessedAt: old)
            let layout = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "layout")
            try Cache.write(Data(count: 1), key: layout, dataVersion: 1)
            #expect(filesExist(for: expired) == (true, true))
            #expect(Cache.totalBytesUpperBound == 5)

            Cache.totalBytesUpperBound = Cache.maxBytes + 512 * 1024 + 1
            Cache.fileManager.enforceCacheSizeLimit()
            #expect(filesExist(for: expired) == (true, true))
            #expect(Cache.totalBytesUpperBound == 5)
        }

        @Test @StorageActor
        func full_cache_removes_all_entries_unused_for_over_90_days() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let cutoff = Date(timeIntervalSinceNow: -90 * 86_400)
            let stored = cutoff.addingTimeInterval(-86_400)
            let oldest = try putEntry(itemId: "oldest", bodySize: Cache.maxBytes, storedAt: stored, lastAccessedAt: stored)
            let expired = try putEntry(itemId: "X", bodySize: 4, storedAt: stored,
                                       lastAccessedAt: cutoff.addingTimeInterval(-60))
            let active = try putEntry(itemId: "X", eligible: true, bodySize: 2, storedAt: stored,
                                      lastAccessedAt: cutoff.addingTimeInterval(60))
            let reused = try putEntry(itemId: "Y", bodySize: 1, storedAt: stored, lastAccessedAt: stored)
            #expect(Cache.read(reused) != nil)
            // A clock change can put the last read before the write.
            let protected = try putEntry(itemId: "Z", bodySize: 1, storedAt: Date(), lastAccessedAt: stored)

            let layout = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "layout")
            try Cache.write(Data(count: 512 * 1024), key: layout, dataVersion: 1)

            #expect(filesExist(for: oldest) == (false, false))
            #expect(filesExist(for: expired) == (false, false))
            #expect(filesExist(for: active) == (true, true))
            #expect(filesExist(for: reused) == (true, true))
            #expect(filesExist(for: protected) == (true, true))
            #expect(Cache.totalBytesUpperBound == 512 * 1024 + 4)
        }

        @Test @StorageActor
        func overflow_trims_to_limit_even_when_expiration_brings_size_back_to_threshold() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let old = Date(timeIntervalSinceNow: -91 * 86_400)
            let tolerance = 512 * 1024
            let expired = try putEntry(itemId: "X", bodySize: 1, storedAt: old, lastAccessedAt: old)
            let lru = try putEntry(itemId: "Y", bodySize: tolerance, storedAt: old,
                                   lastAccessedAt: Date(timeIntervalSinceNow: -3600))
            let active = try putEntry(itemId: "Z", bodySize: Cache.maxBytes - tolerance,
                                      storedAt: old, lastAccessedAt: Date())
            let layout = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "layout")
            try Cache.write(Data(count: tolerance - 1), key: layout, dataVersion: 1)
            #expect(filesExist(for: expired) == (true, true))
            #expect(filesExist(for: lru) == (true, true))
            #expect(Cache.totalBytesUpperBound == Cache.maxBytes + tolerance)

            try Cache.write(Data(count: tolerance), key: layout, dataVersion: 2)
            #expect(filesExist(for: expired) == (false, false))
            #expect(filesExist(for: lru) == (false, false))
            #expect(filesExist(for: active) == (true, true))
            #expect(Cache.totalBytesUpperBound == Cache.maxBytes)
        }

        @Test @StorageActor
        func eviction_starts_above_40_mib_plus_512_kib_and_returns_to_40_mib() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let limit = 40 * 1024 * 1024
            let tolerance = 512 * 1024
            #expect(Cache.maxBytes == limit)
            #expect(Cache.evictionGracePeriod == 15 * 60)
            let now = Date()
            let old = try putEntry(itemId: "X", eligible: true, bodySize: 1,
                                   storedAt: now.addingTimeInterval(-16 * 60),
                                   lastAccessedAt: now.addingTimeInterval(-10 * 60))
            let next = try putEntry(itemId: "Y", bodySize: tolerance,
                                    storedAt: now.addingTimeInterval(-16 * 60),
                                    lastAccessedAt: now.addingTimeInterval(-9 * 60))
            // Accessed less recently than the eligible pair, but still within the 15-minute grace period.
            let recent = now.addingTimeInterval(-14 * 60)
            let protected = try putEntry(itemId: "X", bodySize: limit - tolerance - 1,
                                         storedAt: recent, lastAccessedAt: recent)
            Cache.fileManager.enforceCacheSizeLimit()
            #expect(Cache.totalBytesUpperBound == limit)
            #expect(filesExist(for: old) == (true, true))

            let shared = Cache.ItemKey(scope: .shared, itemType: .flowLayout, itemId: "layout")
            try Cache.write(Data(count: tolerance), key: shared, dataVersion: 0)
            #expect(Cache.totalBytesUpperBound == limit + tolerance)
            #expect(filesExist(for: old) == (true, true))

            resetCacheCounters()
            Cache.fileManager.enforceCacheSizeLimit()
            #expect(Cache.totalBytesUpperBound == limit + tolerance)
            #expect(filesExist(for: old) == (true, true))
            #expect(filesExist(for: next) == (true, true))

            try Cache.write(Data(count: tolerance + 1), key: shared, dataVersion: 1)
            #expect(filesExist(for: old) == (false, false))
            #expect(filesExist(for: next) == (false, false))
            #expect(filesExist(for: protected) == (true, true))
            #expect(filesExist(for: shared) == (true, true))
            #expect(Cache.totalBytesUpperBound == limit)
            #expect(collectAllMeta().reduce(0) { $0 + $1.size } == limit)
            #expect(Cache.nextEvictionScanAllowedAt == nil)
        }

        @Test @StorageActor
        func eviction_skips_scan_at_threshold_and_rechecks_an_overestimate_above_it() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            // A bulk removal can leave the in-memory estimate higher than the actual size.
            Cache.totalBytesUpperBound = Cache.maxBytes
            let key = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "X")
            let tolerance = 512 * 1024
            try Cache.write(Data(count: tolerance), key: key, dataVersion: 1)
            #expect(Cache.totalBytesUpperBound == Cache.maxBytes + tolerance)

            try Cache.write(Data(count: tolerance + 1), key: key, dataVersion: 2)
            #expect(Cache.totalBytesUpperBound == tolerance + 1)
            #expect(filesExist(for: key) == (true, true))
        }

        @Test @StorageActor
        func eviction_discards_unsupported_format_even_under_limit() throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let key = try putEntry(itemId: "stale", bodySize: 8, storedAt: Date(), lastAccessedAt: Date())
            try overwriteMetaSchemaVersion(99, for: key)
            Cache.fileManager.enforceCacheSizeLimit()

            #expect(filesExist(for: key) == (false, false))
            #expect(Cache.totalBytesUpperBound == 0)
        }

        @Test(arguments: [
            Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "Y"),
            Cache.ItemKey(scope: .segment("B", eligible: false), itemType: .flowVariants, itemId: "X"),
            Cache.ItemKey(scope: .segment("A", eligible: true), itemType: .flowVariants, itemId: "X"),
        ], [true, false])
        @StorageActor
        func mismatched_key_removes_only_the_corrupt_pair(corrupt: Cache.ItemKey, duringScan: Bool) throws {
            let root = prepareCacheTest()
            defer { cleanupCacheTest(root) }

            let valid = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "X")
            let body = Data("valid".utf8)
            configureCache(maxBytes: body.count, evictionGracePeriod: 0)
            try Cache.write(body, key: valid, dataVersion: 1)
            // The copy has no eligibility flag. Evicting by its decoded key would delete the valid pair.
            try writeRawMeta(Data(contentsOf: valid.metaFileURL), for: corrupt)
            try writeRawBody(Data(count: body.count), for: corrupt)
            if duringScan {
                resetCacheCounters()
                Cache.fileManager.enforceCacheSizeLimit()
                #expect(Cache.totalBytesUpperBound == body.count)
            } else {
                #expect(Cache.read(corrupt) == nil)
            }

            #expect(filesExist(for: corrupt) == (false, false))
            #expect(Cache.read(valid) == body)
        }

        @Test func eviction_removes_oldest_by_lastAccessedAt() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            // Removing the coldest entry leaves 51 bytes, below the 60-byte target.
            await configureCache(maxBytes: 60, evictionGracePeriod: 3600)

            let oldStored = Date(timeIntervalSinceNow: -7200) // 2h ago → out of grace
            let k1 = try await putEntry(itemId: "o1",
                                        bodySize: 512 * 1024 + 50,
                                        storedAt: oldStored,
                                        lastAccessedAt: Date(timeIntervalSinceNow: -600)) // coldest (10 min ago)
            let k2 = try await putEntry(itemId: "o2",
                                        bodySize: 50,
                                        storedAt: oldStored.addingTimeInterval(-60),
                                        lastAccessedAt: Date(timeIntervalSinceNow: -60)) // warmer (1 min ago)

            // putEntry bypasses enforceCacheSizeLimit; one real write triggers it.
            let triggerKey = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "trigger")
            // Reset upper-bound so eviction does a fresh scan over our hand-crafted metas.
            await resetCacheCounters()
            _ = try await Cache.write(Data(count: 1), key: triggerKey, dataVersion: 0) { _, _ in true }

            // Exact post-state: k1 evicted, k2 + trigger survive.
            let files1 = await filesExist(for: k1)
            let files2 = await filesExist(for: k2)
            let filesT = await filesExist(for: triggerKey)
            #expect(!files1.meta && !files1.body, "coldest entry k1 must be evicted")
            #expect(files2.meta && files2.body, "warmer entry k2 must survive")
            #expect(filesT.meta && filesT.body, "fresh trigger must survive (grace-protected)")

            let entries = await collectAllMeta()
            let total = entries.reduce(0) { $0 + $1.size }
            #expect(total <= 60)
        }

        @Test func eviction_grace_protects_young_records() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            await configureCache(maxBytes: 50, evictionGracePeriod: 3600)

            // All entries are fresh (storedAt = now) → grace protects them.
            let now = Date()
            let k1 = try await putEntry(itemId: "o1",
                                        bodySize: 512 * 1024,
                                        storedAt: now,
                                        lastAccessedAt: now)
            let k2 = try await putEntry(itemId: "o2",
                                        bodySize: 40,
                                        storedAt: now,
                                        lastAccessedAt: now)
            let k3 = try await putEntry(itemId: "o3",
                                        bodySize: 40,
                                        storedAt: now,
                                        lastAccessedAt: now)

            // Trigger eviction.
            let trigger = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "trigger")
            _ = try await Cache.write(Data(count: 1), key: trigger, dataVersion: 0) { _, _ in true }

            // All three should survive despite exceeding the limit.
            #expect(await Cache.nextEvictionScanAllowedAt != nil)
            for k in [k1, k2, k3] {
                let files = await filesExist(for: k)
                #expect(files.meta && files.body, "Entry \(k.itemId) is grace-protected; should not be evicted")
            }
        }

        @Test func eviction_no_op_when_under_limit() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            await configureCache(maxBytes: 1024, evictionGracePeriod: 3600)

            let oldStored = Date(timeIntervalSinceNow: -7200)
            let k = try await putEntry(itemId: "o1",
                                       bodySize: 100,
                                       storedAt: oldStored,
                                       lastAccessedAt: oldStored)

            // Trigger eviction. Total size ~100+1 < 1024 → nothing removed.
            let trigger = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "trigger")
            _ = try await Cache.write(Data(count: 1), key: trigger, dataVersion: 0) { _, _ in true }

            let files = await filesExist(for: k)
            #expect(files.meta && files.body)
        }

        @Test func eviction_sets_cooldown_when_grace_blocks_eviction() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            // 100s grace, all entries fresh → grace blocks every eviction candidate.
            await configureCache(maxBytes: 30, evictionGracePeriod: 100)

            let now = Date()
            _ = try await putEntry(itemId: "o1",
                                   bodySize: 512 * 1024,
                                   storedAt: now,
                                   lastAccessedAt: now)
            _ = try await putEntry(itemId: "o2",
                                   bodySize: 40,
                                   storedAt: now,
                                   lastAccessedAt: now)

            // Trigger a real write so enforceCacheSizeLimit runs.
            await resetCacheCounters()
            let trigger = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "trigger")
            _ = try await Cache.write(Data(count: 1), key: trigger, dataVersion: 0) { _, _ in true }

            // Cooldown must be set, pointing roughly at storedAt + gracePeriod (~now + 100s).
            let cooldown = await Cache.nextEvictionScanAllowedAt
            #expect(cooldown != nil)
            if let cooldown {
                let expected = now.addingTimeInterval(100)
                #expect(abs(cooldown.timeIntervalSince(expected)) < 5)
            }
        }

        @Test func totalBytesUpperBound_never_underestimates_actual_size() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            await configureCache(maxBytes: 10000, evictionGracePeriod: 3600)

            // Three writes; the in-memory upper bound is updated incrementally.
            let k1 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "a")
            let k2 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "b")
            let k3 = Cache.ItemKey(scope: .segment("A", eligible: false), itemType: .flowVariants, itemId: "c")
            _ = try await Cache.write(Data(count: 100), key: k1, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(Data(count: 100), key: k2, dataVersion: 0) { _, _ in true }
            _ = try await Cache.write(Data(count: 100), key: k3, dataVersion: 0) { _, _ in true }

            // After three writes the upper bound should equal the actual size.
            let metasAll = await collectAllMeta()
            let actualAll = metasAll.reduce(0) { $0 + $1.size }
            let upperAll = await Cache.totalBytesUpperBound
            #expect(upperAll != nil)
            #expect(upperAll ?? -1 >= actualAll)

            // Bulk-remove via removeCacheItem bypasses the counter delta.
            // The upper bound becomes an overestimate — but never an underestimate.
            await removeCacheItem(for: k2)

            let metasAfter = await collectAllMeta()
            let actualAfter = metasAfter.reduce(0) { $0 + $1.size }
            let upperAfter = await Cache.totalBytesUpperBound
            #expect(upperAfter != nil)
            #expect(upperAfter ?? -1 >= actualAfter, "upper bound must never underestimate actual size")
        }

        @Test func eviction_clears_cooldown_when_freed_under_limit() async throws {
            let root = await prepareCacheTest()
            defer { cleanupCacheTest(root) }

            await configureCache(maxBytes: 50, evictionGracePeriod: 3600)

            let oldStored = Date(timeIntervalSinceNow: -7200)
            _ = try await putEntry(itemId: "o1",
                                   bodySize: 512 * 1024 + 50,
                                   storedAt: oldStored,
                                   lastAccessedAt: Date(timeIntervalSinceNow: -600))

            await resetCacheCounters()
            let trigger = Cache.ItemKey(scope: .shared, itemType: .flow, itemId: "trigger")
            _ = try await Cache.write(Data(count: 1), key: trigger, dataVersion: 0) { _, _ in true }

            // Eviction succeeded; no cooldown should be set.
            #expect(await Cache.totalBytesUpperBound == 1)
            let cooldown = await Cache.nextEvictionScanAllowedAt
            #expect(cooldown == nil)
        }
    }
}

#endif

