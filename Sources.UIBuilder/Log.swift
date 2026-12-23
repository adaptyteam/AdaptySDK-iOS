//
//  Log.swift
//  Adapty
//
//  Created by Alexey Goncharov on 9/22/25.
//

import AdaptyLogger
import Foundation

enum Log {
    static var stamp: String {
        AdaptyLogger.stamp
    }

    static func Category(name: String) -> AdaptyLogger.Category {
        AdaptyLogger.Category(
            subsystem: "io.adapty.ui",
            version: AdaptyUISchema.formatVersion,
            name: name
        )
    }

    static let app = Category(name: "public")
    static let ui = Category(name: "ui")
    static let cache = Category(name: "AdaptyMediaCache")
    static let prefetcher = Category(name: "ImageUrlPrefetcher")

    static let viewState = Category(name: "viewState")
    static let js = Category(name: "js")
}

extension Dictionary where Key == String {
    /// `[A: 1, B: 2]` with keys sorted, so logs of two runs diff cleanly.
    var sortedLogDescription: String {
        "[" + sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") + "]"
    }
}
