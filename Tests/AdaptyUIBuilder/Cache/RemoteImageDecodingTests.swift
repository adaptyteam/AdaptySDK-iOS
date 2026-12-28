//
//  RemoteImageDecodingTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import CoreGraphics
import Foundation
import Testing
#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// An image loaded by `url` is decoded from data. An animated image without
/// playback is still: it shows its first frame.
@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Assets"),
    .feature("Remote Image Decoding"),
    .risk(.high),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
struct RemoteImageDecodingTests {
    /// Three 4×4 frames: red, green, blue. Each animation format in two
    /// variants where the format has a loop count: played once and looped.
    enum Fixture: String, CaseIterable, CustomTestStringConvertible {
        case webpPlayedOnce
        case webpLooped
        case gif
        case apng

        var testDescription: String { rawValue }

        var data: Data {
            let base64 = switch self {
            case .webpPlayedOnce:
                "UklGRroAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAQBBTk1GKgAAAAAAAAAAAAMAAAMAACwBAAJWUDhMEQAAAC8DwAAAB9Cclrem/4GI6H8AAEFOTUYqAAAAAAAAAAAAAwAAAwAAWAIAAFZQOEwRAAAALwPAAAAHUNAO9aj/gYjofwAAQU5NRioAAAAAAAAAAAADAAADAACEAwAAVlA4TBEAAAAvA8AAAAdQxHq0vP+BiOh/AAA="
            case .webpLooped:
                "UklGRroAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAABBTk1GKgAAAAAAAAAAAAMAAAMAACwBAAJWUDhMEQAAAC8DwAAAB9Cclrem/4GI6H8AAEFOTUYqAAAAAAAAAAAAAwAAAwAAWAIAAFZQOEwRAAAALwPAAAAHUNAO9aj/gYjofwAAQU5NRioAAAAAAAAAAAADAAADAACEAwAAVlA4TBEAAAAvA8AAAAdQxHq0vP+BiOh/AAA="
            case .gif:
                "R0lGODlhBAAEAIEAAOU5NQAAAAAAAAAAACH5BAAeAAAALAAAAAAEAAQAAAgJAAEIHEiwIICAACH5BAE8AAEALAAAAAAEAAQAgUOgRwAAAAAAAAAAAAgJAAEIHEiwIICAACH5BAFaAAEALAAAAAAEAAQAgR6I5QAAAAAAAAAAAAgJAAEIHEiwIICAADs="
            case .apng:
                "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACGFjVEwAAAADAAAAAbnqilYAAAAaZmNUTAAAAAAAAAAEAAAABAAAAAAAAAAAASwD6AAAHayQ0QAAABNJREFUeJxjfGppygADTHAWXg4AQ+oBW8lFEW0AAAAaZmNUTAAAAAEAAAAEAAAABAAAAAAAAAAAAlgD6AAADBlOpAAAABdmZEFUAAAAAnicY3Re4M4AA0xwFl4OADs0ATK7b6Z+AAAAGmZjVEwAAAADAAAABAAAAAQAAAAAAAAAAAOEA+gAAGbW3LAAAAAXZmRBVAAAAAR4nGOU63jKAANMcBZeDgBNYwGTewBHHAAAAABJRU5ErkJggg=="
            }
            return Data(base64Encoded: base64)!
        }
    }

    @Test("An animated image decodes to its first frame", arguments: Fixture.allCases)
    func animatedImageDecodesToFirstFrame(_ fixture: Fixture) throws {
        let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.image(data: fixture.data, scale: 3))
        let cgImage = try #require(KingfisherWrapper(image).cgImage)
        let pixel = try #require(Self.centerPixel(of: cgImage))
        #expect(Self.isRed(pixel), "decoded \(pixel)")
    }

    #if canImport(UIKit)
    /// Not only the `cgImage`: the image UIKit and SwiftUI draw is the first frame too.
    @Test("An animated image draws its first frame", arguments: Fixture.allCases)
    @MainActor
    func animatedImageDrawsFirstFrame(_ fixture: Fixture) throws {
        let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.image(data: fixture.data, scale: 3))
        let size = image.size

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        let drawnImage = try #require(drawn.cgImage)
        let drawnPixel = try #require(Self.centerPixel(of: drawnImage))
        #expect(Self.isRed(drawnPixel), "UIKit drew \(drawnPixel)")

        let renderer = ImageRenderer(content: Image(uiImage: image).resizable().frame(width: size.width, height: size.height))
        renderer.scale = 3
        let rendered = try #require(renderer.cgImage)
        let renderedPixel = try #require(Self.centerPixel(of: rendered))
        #expect(Self.isRed(renderedPixel), "SwiftUI rendered \(renderedPixel)")
    }

    /// The frame `UIImage(data:)` gives draws right in Core Graphics, but on screen it may come
    /// out with red and blue swapped. An animated WebP is redrawn into an ordinary 32-bit
    /// bitmap, which the screen takes the same way as Core Graphics.
    @Test(
        "An animated WebP decodes to a plain 32-bit bitmap",
        arguments: [Fixture.webpPlayedOnce, .webpLooped]
    )
    func animatedWebPDecodesToPlainBitmap(_ fixture: Fixture) throws {
        let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.image(data: fixture.data, scale: 3))
        let cgImage = try #require(image.cgImage)
        #expect(cgImage.alphaInfo == .premultipliedFirst)
        #expect(cgImage.byteOrderInfo == .order32Little)
        #expect(cgImage.utType == nil)
    }

    @Test("An animated image keeps the scale it is decoded at", arguments: Fixture.allCases)
    func animatedImageKeepsScale(_ fixture: Fixture) throws {
        let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.image(data: fixture.data, scale: 3))
        #expect(image.scale == 3)
        #expect(image.size == CGSize(width: 4.0 / 3, height: 4.0 / 3))
        #expect(image.images == nil)
    }
    #endif

    private struct Pixel: CustomStringConvertible {
        let red, green, blue: UInt8
        var description: String { "rgb(\(red), \(green), \(blue))" }
    }

    /// The first frame of every fixture is #E53935; the others are green and blue.
    private static func isRed(_ pixel: Pixel) -> Bool {
        pixel.red > 200 && pixel.green < 100 && pixel.blue < 100
    }

    /// RGB of the pixel in the middle of `image`, drawn into an sRGB buffer.
    private static func centerPixel(of image: CGImage) -> Pixel? {
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            let x = -CGFloat(image.width / 2)
            let y = -CGFloat(image.height / 2)
            context.draw(image, in: CGRect(x: x, y: y, width: CGFloat(image.width), height: CGFloat(image.height)))
            return true
        }
        guard drawn else { return nil }
        return Pixel(red: pixel[0], green: pixel[1], blue: pixel[2])
    }
}
