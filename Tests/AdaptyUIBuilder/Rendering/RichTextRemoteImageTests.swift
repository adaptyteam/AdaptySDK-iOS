//
//  RichTextRemoteImageTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

import Combine
@testable import AdaptyUIBuilder
import Foundation
import Testing
import UIKit

@Suite("Rich text remote images", .tags(.logic), .serialized)
@MainActor
struct RichTextRemoteImageTests {
    private static let font = UIFont.systemFont(ofSize: 20)

    private static func image(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
    }

    private static func url() throws -> URL {
        try #require(URL(string: "https://stub.adapty.test/text-\(UUID().uuidString).png"))
    }

    @Test("An image in the memory cache is drawn right away")
    func memoryHit() throws {
        let url = try Self.url()
        MediaCache.cache.store(Self.image(.red), forKey: url.cacheKey, toDisk: false)
        defer { MediaCache.cache.removeImage(forKey: url.cacheKey) }

        let image = try #require(AdaptyUIResolvedImageAsset.remote(url: url, preview: nil).textAttachmentImage(font: Self.font))
        // The renderer rounds the size to whole pixels.
        #expect(abs(image.size.height - Self.font.capHeight) < 0.5)
        #expect(abs(image.size.width - 2 * Self.font.capHeight) < 0.5)
    }

    @Test("A missing image is drawn as its preview, without a preview as nothing")
    func miss() throws {
        let preview = Self.image(.blue)
        #expect(AdaptyUIResolvedImageAsset.remote(url: try Self.url(), preview: preview).textAttachmentImage(font: Self.font) != nil)
        #expect(AdaptyUIResolvedImageAsset.remote(url: try Self.url(), preview: nil).textAttachmentImage(font: Self.font) == nil)
    }

    @Test("A missing image is loaded, and the texts are built again")
    func load() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("text-\(UUID().uuidString).png")
        try #require(Self.image(.green).pngData()).write(to: file)
        defer {
            try? FileManager.default.removeItem(at: file)
            MediaCache.cache.removeImage(forKey: file.cacheKey)
        }

        let remoteImages = AdaptyUIRichTextRemoteImages.shared
        var changes = 0
        let subscription = remoteImages.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }

        #expect(remoteImages.image(file) == nil)
        for _ in 0 ..< 200 where changes == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(changes == 1)
        #expect(remoteImages.image(file) != nil)
    }
}

#endif
