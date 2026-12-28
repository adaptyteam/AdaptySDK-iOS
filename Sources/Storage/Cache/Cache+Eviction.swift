//
//  Cache+Eviction.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 11.05.2026.
//

import Foundation

@StorageActor
extension FileManager {
    /// Allow 512 KiB above the target so small writes can share one LRU scan.
    /// On overflow, discard entries unused for over 90 days, then trim to maxBytes by LRU.
    func enforceCacheSizeLimit() {
        let threshold = Cache.maxBytes + 512 * 1024
        if let current = Cache.totalBytesUpperBound, current <= threshold {
            return
        }
        if let cooldownUntil = Cache.nextEvictionScanAllowedAt, Date() < cooldownUntil {
            return
        }

        guard fileExists(atPath: Cache.rootDirectory.path) else {
            Cache.totalBytesUpperBound = 0
            Cache.nextEvictionScanAllowedAt = nil
            return
        }
        guard let enumerator = enumerator(
            at: Cache.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .producesRelativePathURLs]
        ) else {
            Cache.totalBytesUpperBound = 0
            Cache.nextEvictionScanAllowedAt = nil
            return
        }

        var totalSize = 0
        var items: [Cache.Meta] = []
        for case let url as URL in enumerator where url.pathExtension == Cache.metaFileExtension {
            guard
                let meta = try? Cache.Meta(from: url),
                meta.schemaVersion == meta.key.itemType.schemaVersion,
                meta.key.relativeMetaFilePath == url.relativePath
            else {
                // An invalid key may point to another entry. Remove only the pair we scanned.
                let dataFileURL = url.deletingPathExtension().appendingPathExtension(Cache.dataFileExtension)
                removeCacheItem(metaFileURL: url, dataFileURL: dataFileURL)
                continue
            }
            totalSize += meta.size
            items.append(meta)
        }

        let now = Date()
        let graceCutoff = now.addingTimeInterval(-Cache.evictionGracePeriod)
        let exceededThreshold = totalSize > threshold
        if exceededThreshold {
            let expirationDate = now.addingTimeInterval(-90 * 24 * 60 * 60)
            items.removeAll { meta in
                guard meta.lastAccessedAt < expirationDate, meta.storedAt <= graceCutoff else { return false }
                removeCacheItem(key: meta.key)
                totalSize -= meta.size
                return true
            }
        }

        guard exceededThreshold, totalSize > Cache.maxBytes else {
            Cache.totalBytesUpperBound = totalSize
            Cache.nextEvictionScanAllowedAt = nil
            return
        }

        let candidates = items
            .filter { $0.storedAt <= graceCutoff }
            .sorted { $0.lastAccessedAt < $1.lastAccessedAt }

        let needToFree = totalSize - Cache.maxBytes
        var freed = 0
        for item in candidates {
            if freed >= needToFree { break }
            // delete-meta-first
            removeCacheItem(key: item.key)
            freed += item.size
        }
        Cache.totalBytesUpperBound = totalSize - freed

        if freed >= needToFree {
            Cache.nextEvictionScanAllowedAt = nil
        } else {
            // Grace blocked further eviction. Postpone the next scan until the
            // earliest currently-grace-protected item could exit grace.
            Cache.nextEvictionScanAllowedAt = items
                .filter { $0.storedAt > graceCutoff }
                .map { $0.storedAt.addingTimeInterval(Cache.evictionGracePeriod) }
                .min()
        }
    }
}
