//
//  Cache.ItemKey.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 08.05.2026.
//

import Foundation

extension Cache {
    struct ItemKey: Hashable, Sendable {
        let scope: Scope
        let itemType: ItemType
        let itemId: String
    }
}

extension Cache.ItemKey {
    enum Scope: Hashable, Sendable {
        case segment(String, eligible: Bool)
        case shared
    }
}

extension Cache.ItemKey: CustomStringConvertible {
    var description: String {
        let item = "\(itemType.rawValue)\\<\(itemId)>"
        switch scope {
        case let .segment(segmentId, _): return "segment-\(segmentId)\\\(item)\(filenameSuffix)"
        case .shared: return item
        }
    }
}

extension Cache.ItemKey {
    private var filenameSuffix: String {
        if case .segment(_, eligible: true) = scope { return "-eligible" }
        return ""
    }

    @inlinable
    var filename: String {
        itemId.sha256.hexString + filenameSuffix
    }
}

@StorageActor
extension Cache.ItemKey {
    @inlinable
    var directory: URL {
        Cache.directory(for: scope, itemType: itemType)
    }

    var relativeMetaFilePath: String {
        "\(Cache.directoryName(for: scope))/\(itemType.rawValue)/\(filename).\(Cache.metaFileExtension)"
    }

    @inlinable
    var metaFileURL: URL {
        Cache.rootDirectory.appendingPathComponent(relativeMetaFilePath, isDirectory: false)
    }

    @inlinable
    var dataFileURL: URL {
        directory
            .appendingPathComponent(filename)
            .appendingPathExtension(Cache.dataFileExtension)
    }
}
