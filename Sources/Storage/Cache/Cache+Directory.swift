//
//  Cache+Directory.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 07.05.2026.
//

import Foundation

@StorageActor
extension Cache {
    static let metaFileExtension = "meta"
    static let dataFileExtension = "data"
    static let sharedDirectoryName = "shared"
    static let segmentDirectoryPrefix = "segment-"

    static var rootDirectory: URL = {
        let fm = fileManager

        let caches = (
            try? fm.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        ) ?? fm.temporaryDirectory

        return rootDirectory(in: caches, bundleIdentifier: Environment.Application.bundleIdentifier)
    }()

    static func rootDirectory(in caches: URL, bundleIdentifier: String?) -> URL {
        #if os(macOS)
        // Unsandboxed macOS apps share the user's Caches directory.
        var caches = caches
        if let bundleIdentifier = bundleIdentifier.nonEmptyOrNil {
            caches.appendPathComponent(bundleIdentifier, isDirectory: true)
        }
        #endif
        return caches.appendingPathComponent("sdk.adapty.io", isDirectory: true)
    }

    @inlinable
    static func segmentDirectoryName(_ segmentId: String) -> String {
        segmentDirectoryPrefix + segmentId.sha256.hexString
    }

    @inlinable
    static func directoryName(for scope: ItemKey.Scope) -> String {
        switch scope {
        case let .segment(segmentId, _): segmentDirectoryName(segmentId)
        case .shared: sharedDirectoryName
        }
    }

    @inlinable
    static func directory(for scope: ItemKey.Scope) -> URL {
        rootDirectory
            .appendingPathComponent(directoryName(for: scope), isDirectory: true)
    }

    @inlinable
    static func directory(for scope: ItemKey.Scope, itemType: Cache.ItemType) -> URL {
        directory(for: scope)
            .appendingPathComponent(itemType.rawValue, isDirectory: true)
    }
}
