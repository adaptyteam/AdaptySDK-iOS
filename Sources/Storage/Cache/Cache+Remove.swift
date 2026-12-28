//
//  Cache+Remove.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 12.05.2026.
//

import Foundation

private let log = Log.cache

@StorageActor
extension Cache {
    @inlinable
    static func removeAll() {
        do {
            try fileManager.removeItem(at: rootDirectory)
            log.verbose("cache.removeAll[complete]")
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            log.verbose("cache.removeAll[complete]: directory did not exist")
        } catch {
            log.verbose("cache.removeAll[error]: \(error)")
        }
        totalBytesUpperBound = 0
        nextEvictionScanAllowedAt = nil
    }

    static func removeOtherSegments(_ segmentId: String) {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.fileResourceTypeKey]
        ) else { return }

        let current = segmentDirectoryName(segmentId)
        for entry in entries {
            let name = entry.lastPathComponent
            guard name != current, name.hasPrefix(segmentDirectoryPrefix) else { continue }
            let hash = name.dropFirst(segmentDirectoryPrefix.count)
            guard
                hash.utf8.count == 64, hash.allSatisfy(\.isHexDigit),
                (try? entry.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType) == .directory
            else { continue }
            try? fileManager.removeItem(at: entry)
        }
    }
}

@StorageActor
extension FileManager {
    func removeCacheItem(key: Cache.ItemKey) {
        removeCacheItem(
            metaFileURL: key.metaFileURL,
            dataFileURL: key.dataFileURL
        )
    }

    func removeCacheItem(metaFileURL: URL, dataFileURL: URL) {
        try? removeItem(at: metaFileURL)
        try? removeItem(at: dataFileURL)
    }
}
