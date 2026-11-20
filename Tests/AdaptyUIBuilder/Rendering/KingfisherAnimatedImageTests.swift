//
//  KingfisherAnimatedImageTests.swift
//  AdaptyTests
//
//  Ported from Kingfisher 8.16.0 (MIT), Tests/KingfisherTests/ImageExtensionTests.swift:
//  the animated GIF tests of `ImageExtensionTests`, and `AnimatedImageViewAnimatorTests`,
//  `AnimatedImageViewLayoutTests`, `AnimatedImageViewBackgroundPurgeTests`.
//  Converted from XCTest to Swift Testing, iOS branches only.
//
//  The upstream fixtures `dancing-banana.gif` and `single-frame.gif` are replaced with GIFs
//  generated in code with the same canvas size, frame count, frame rects, disposal and delays.
//
//  Original notice:
//
//  ImageExtensionTests.swift
//  Kingfisher
//
//  Created by Wei Wang on 15/10/24.
//
//  Copyright (c) 2019 Wei Wang <onevcat@gmail.com>
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
//  THE SOFTWARE.

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import Foundation
import ImageIO
import Testing
import UIKit

@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Images"),
    .feature("Kingfisher Animated Image"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
struct KingfisherAnimatedImageTests {}

// MARK: - ImageExtensionTests (animated parts)

extension KingfisherAnimatedImageTests {
    @Suite("Image extension")
    struct ImageExtension {
        @Test func generateGIFImage() throws {
            let options = ImageCreatingOptions()
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: options))
            #expect(image.kf.imageFrameCount == 8)
        }

        @Test func scaleForGIFImage() throws {
            let options = ImageCreatingOptions(scale: 2.0, duration: 0.0, preloadAll: false, onlyFirstFrame: false)
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: options))
            #expect(image.scale == 2.0)
        }

        /// Upstream checks `gifRepresentation()`, which is not vendored. Here the GIF bytes come back
        /// from `data(format: .GIF)`, which returns `animatedImageData`.
        @Test func gifRepresentation() throws {
            let options = ImageCreatingOptions()
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: options))
            let data = try #require(image.kf.data(format: .GIF))

            #expect(data.kf.imageFormat == .GIF)
            #expect(data == testImageGIFData)

            let preloadOptions = ImageCreatingOptions(preloadAll: true)
            let allLoadImage = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: data, options: preloadOptions))
            let allLoadData = try #require(allLoadImage.kf.data(format: .GIF))
            #expect(allLoadData.kf.imageFormat == .GIF)
            #expect(allLoadData == testImageGIFData)
        }

        @Test func generateSingleFrameGIFImage() throws {
            let options = ImageCreatingOptions()
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageSingleFrameGIFData, options: options))
            #expect(image.kf.imageFrameCount == 1)
        }

        @Test func preloadAllAnimationData() throws {
            let preloadOptions = ImageCreatingOptions(preloadAll: true)
            let image = try #require(
                KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageSingleFrameGIFData, options: preloadOptions),
                "The image should be initiated."
            )
            #expect(image.kf.imageSource == nil, "Image source should be nil")

            // Adapty: upstream compares duration and frame count with themselves; check real values
            // on the multi-frame fixture (8 frames, 100 ms each).
            let animated = try #require(
                KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: preloadOptions)
            )
            #expect(animated.images?.count == 8)
            #expect(abs(animated.duration - 0.8) < 0.001)
        }

        @Test func loadOnlyFirstFrame() throws {
            let preloadOptions = ImageCreatingOptions(preloadAll: true, onlyFirstFrame: true)
            let image = try #require(
                KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: preloadOptions),
                "The image should be initiated."
            )
            #expect(image.kf.images == nil, "The image should be nil")
        }

        @Test func sizeConstraintByAnchor() {
            let size = CGSize(width: 100, height: 100)

            let topLeft = CGPoint(x: 0, y: 0)
            let top = CGPoint(x: 0.5, y: 0)
            let topRight = CGPoint(x: 1, y: 0)
            let center = CGPoint(x: 0.5, y: 0.5)
            let bottomRight = CGPoint(x: 1, y: 1)
            let invalidAnchor = CGPoint(x: -1, y: 2)

            let inSize = CGSize(width: 20, height: 20)
            let outX = CGSize(width: 120, height: 20)
            let outY = CGSize(width: 20, height: 120)
            let outSize = CGSize(width: 120, height: 120)

            let kf = size.kf

            #expect(kf.constrainedRect(for: inSize, anchor: topLeft) == CGRect(x: 0, y: 0, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: topLeft) == CGRect(x: 0, y: 0, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: topLeft) == CGRect(x: 0, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: topLeft) == CGRect(x: 0, y: 0, width: 100, height: 100))

            #expect(kf.constrainedRect(for: inSize, anchor: top) == CGRect(x: 40, y: 0, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: top) == CGRect(x: 0, y: 0, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: top) == CGRect(x: 40, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: top) == CGRect(x: 0, y: 0, width: 100, height: 100))

            #expect(kf.constrainedRect(for: inSize, anchor: topRight) == CGRect(x: 80, y: 0, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: topRight) == CGRect(x: 0, y: 0, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: topRight) == CGRect(x: 80, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: topRight) == CGRect(x: 0, y: 0, width: 100, height: 100))

            #expect(kf.constrainedRect(for: inSize, anchor: center) == CGRect(x: 40, y: 40, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: center) == CGRect(x: 0, y: 40, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: center) == CGRect(x: 40, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: center) == CGRect(x: 0, y: 0, width: 100, height: 100))

            #expect(kf.constrainedRect(for: inSize, anchor: bottomRight) == CGRect(x: 80, y: 80, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: bottomRight) == CGRect(x: 0, y: 80, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: bottomRight) == CGRect(x: 80, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: bottomRight) == CGRect(x: 0, y: 0, width: 100, height: 100))

            #expect(kf.constrainedRect(for: inSize, anchor: invalidAnchor) == CGRect(x: 0, y: 80, width: 20, height: 20))
            #expect(kf.constrainedRect(for: outX, anchor: invalidAnchor) == CGRect(x: 0, y: 80, width: 100, height: 20))
            #expect(kf.constrainedRect(for: outY, anchor: invalidAnchor) == CGRect(x: 0, y: 0, width: 20, height: 100))
            #expect(kf.constrainedRect(for: outSize, anchor: invalidAnchor) == CGRect(x: 0, y: 0, width: 100, height: 100))
        }

        // MARK: Image cost

        @Test func costForStaticImage() throws {
            let image = testImage
            let cost = image.kf.cost

            let expectedPixels = Int(image.kf.size.width * image.kf.size.height * image.kf.scale * image.kf.scale)
            let bytesPerPixel = try #require(image.kf.cgImage).bitsPerPixel / 8
            #expect(cost == expectedPixels * bytesPerPixel)
            #expect(cost > 0)
        }

        @Test func costForAnimatedImageWithUniqueFrames() throws {
            let options = ImageCreatingOptions(preloadAll: true)
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: options))

            let frameCount = try #require(image.kf.images).count
            try #require(frameCount > 1, "Test requires a multi-frame GIF")

            let expectedPixels = Int(image.kf.size.width * image.kf.size.height * image.kf.scale * image.kf.scale)
            let bytesPerPixel = try #require(image.kf.cgImage).bitsPerPixel / 8
            let expectedCost = expectedPixels * bytesPerPixel * frameCount

            #expect(image.kf.cost == expectedCost)
        }

        @Test func costForAnimatedImageWithDuplicateFrames() throws {
            let frame1 = UIImage.from(color: .red, size: CGSize(width: 10, height: 10))
            let frame2 = UIImage.from(color: .blue, size: CGSize(width: 10, height: 10))

            // 5 entries but only 2 unique objects
            let animatedImage = try #require(UIImage.animatedImage(with: [frame1, frame1, frame2, frame1, frame2], duration: 1.0))

            let expectedPixels = Int(animatedImage.kf.size.width * animatedImage.kf.size.height * animatedImage.kf.scale * animatedImage.kf.scale)
            let bytesPerPixel = try #require(animatedImage.kf.cgImage).bitsPerPixel / 8
            let expectedCost = expectedPixels * bytesPerPixel * 2 // only 2 unique frames

            #expect(animatedImage.kf.images?.count == 5)
            #expect(animatedImage.kf.cost == expectedCost)
        }

        @Test func costForAnimatedImageWithAllIdenticalFrames() throws {
            let frame = UIImage.from(color: .green, size: CGSize(width: 20, height: 20))

            // 10 entries all referencing the same object
            let frames = Array(repeating: frame, count: 10)
            let animatedImage = try #require(UIImage.animatedImage(with: frames, duration: 1.0))

            let expectedPixels = Int(animatedImage.kf.size.width * animatedImage.kf.size.height * animatedImage.kf.scale * animatedImage.kf.scale)
            let bytesPerPixel = try #require(animatedImage.kf.cgImage).bitsPerPixel / 8
            let singleFrameCost = expectedPixels * bytesPerPixel

            #expect(animatedImage.kf.images?.count == 10)
            #expect(animatedImage.kf.cost == singleFrameCost, "Cost should equal a single frame when all frames are identical")
        }

        @Test func costMatchesCacheCost() throws {
            let image = testImage
            #expect(image.cacheCost == image.kf.cost)

            let options = ImageCreatingOptions(preloadAll: true)
            let gifImage = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageGIFData, options: options))
            #expect(gifImage.cacheCost == gifImage.kf.cost)
        }

        @Test func costForSingleFrameGIF() throws {
            let options = ImageCreatingOptions(preloadAll: true)
            let image = try #require(KingfisherWrapper<KFCrossPlatformImage>.animatedImage(data: testImageSingleFrameGIFData, options: options))

            let expectedPixels = Int(image.kf.size.width * image.kf.size.height * image.kf.scale * image.kf.scale)
            let bytesPerPixel = try #require(image.kf.cgImage).bitsPerPixel / 8
            let singleFrameCost = expectedPixels * bytesPerPixel

            #expect(image.kf.cost == singleFrameCost)
        }
    }
}

// MARK: - AnimatedImageViewAnimatorTests

extension KingfisherAnimatedImageTests {
    @Suite("Animator")
    struct AnimatorTests {
        typealias Animator = AnimatedImageView.Animator

        private let fillContentMode: KFCrossPlatformContentMode = .scaleToFill

        @Test func animatorPurgeFramesKeepsCurrentFrameByDefault() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")

            let animator = Animator(
                imageSource: source,
                contentMode: .scaleToFill,
                size: CGSize(width: 40, height: 40),
                imageSize: CGSize(width: 40, height: 40),
                imageScale: 1,
                framePreloadCount: 2,
                repeatCount: .infinite,
                preloadQueue: queue
            )

            animator.prepareFramesAsynchronously()
            queue.sync {}

            #expect(animator.frame(at: 0) != nil)
            #expect(animator.frame(at: 1) != nil)

            animator.purgeFrames()
            queue.sync {}

            #expect(animator.frame(at: 0) != nil)
            #expect(animator.frame(at: 1) == nil)
        }

        @Test func animatorPurgeFramesCanPurgeCurrentFrame() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")

            let animator = Animator(
                imageSource: source,
                contentMode: .scaleToFill,
                size: CGSize(width: 40, height: 40),
                imageSize: CGSize(width: 40, height: 40),
                imageScale: 1,
                framePreloadCount: 2,
                repeatCount: .infinite,
                preloadQueue: queue
            )

            animator.prepareFramesAsynchronously()
            queue.sync {}

            #expect(animator.frame(at: 0) != nil)

            animator.purgeFrames(keepCurrentFrame: false)
            queue.sync {}

            #expect(animator.frame(at: 0) == nil)
        }

        @Test func frameSourceDownsamplesToFitMaxSize() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let frameSource = CGImageFrameSource(data: testImageGIFData, imageSource: source, options: nil)

            let original = frameSource.frame(at: 0, maxSize: nil)
            #expect(original?.width == 365)
            #expect(original?.height == 360)

            for maxSize in [CGSize(width: 40, height: 40), CGSize(width: 100, height: 20), CGSize(width: 20, height: 100)] {
                let frame = frameSource.frame(at: 0, maxSize: maxSize)
                #expect(frame != nil, "\(maxSize)")
                #expect(CGFloat(frame?.width ?? .max) <= maxSize.width, "\(maxSize)")
                #expect(CGFloat(frame?.height ?? .max) <= maxSize.height, "\(maxSize)")
                #expect(CGFloat(frame?.height ?? 0) >= min(maxSize.width, maxSize.height) - 1, "\(maxSize)")
            }
        }

        @Test func downsampledFramesMatchFullFrameRendering() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let frameSource = CGImageFrameSource(data: testImageGIFData, imageSource: source, options: nil)

            func pixels(of image: CGImage, width: Int, height: Int) throws -> [UInt8] {
                var bytes = [UInt8](repeating: 0, count: width * height * 4)
                try bytes.withUnsafeMutableBytes { buffer in
                    let context = try #require(CGContext(
                        data: buffer.baseAddress, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ))
                    context.interpolationQuality = .high
                    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
                return bytes
            }

            for index in 0 ..< frameSource.frameCount {
                let original = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
                let thumbnail = try #require(frameSource.frame(at: index, maxSize: CGSize(width: 40, height: 40)))
                let expected = try pixels(of: original, width: thumbnail.width, height: thumbnail.height)
                let actual = try pixels(of: thumbnail, width: thumbnail.width, height: thumbnail.height)
                #expect(actual == expected, "Frame \(index) should preserve the composited pixels")
            }
        }

        @Test func frameSourceKeepsOriginalSizeWhenMaxSizeDoesNotLimit() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let frameSource = CGImageFrameSource(data: testImageGIFData, imageSource: source, options: nil)

            for maxSize in [CGSize(width: 1000, height: 1000), CGSize(width: 0, height: 1), CGSize(width: 40, height: 0)] {
                let frame = frameSource.frame(at: 0, maxSize: maxSize)
                #expect(frame?.width == 365, "\(maxSize)")
                #expect(frame?.height == 360, "\(maxSize)")
            }
        }

        @Test func frameSourceDownsamplesEveryFrame() throws {
            let source = try #require(CGImageSourceCreateWithData(testImageGIFData as CFData, nil))
            let frameSource = CGImageFrameSource(data: testImageGIFData, imageSource: source, options: nil)
            #expect(frameSource.frameCount > 1)

            for index in 0 ..< frameSource.frameCount {
                let frame = frameSource.frame(at: index, maxSize: CGSize(width: 40, height: 40))
                #expect((frame?.width ?? .max) <= 40, "Frame \(index) should fit in the max size")
                #expect((frame?.height ?? .max) <= 40, "Frame \(index) should fit in the max size")
            }
        }

        @Test func frameSizingFollowsContentMode() {
            let wide = CGSize(width: 800, height: 200)
            let target = CGSize(width: 120, height: 120)

            let fill: KFCrossPlatformContentMode = .scaleAspectFill
            let fit: KFCrossPlatformContentMode = .scaleAspectFit
            let unscaled: KFCrossPlatformContentMode = .center
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: target, contentMode: .scaleToFill, needsPrescaling: true)
                    == .limited(CGSize(width: 480, height: 120))
            )

            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: target, contentMode: fill, needsPrescaling: true)
                    == .limited(CGSize(width: 480, height: 120))
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: target, contentMode: fit, needsPrescaling: true)
                    == .limited(CGSize(width: 120, height: 30))
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: target, contentMode: unscaled, needsPrescaling: true)
                    == .original
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: CGSize(width: 300, height: 300), contentMode: fill, needsPrescaling: true)
                    == .original
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: CGSize(width: 0, height: 120), contentMode: fill, needsPrescaling: true)
                    == .pending
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: .zero, contentMode: unscaled, needsPrescaling: true)
                    == .original
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: target, contentMode: fill, needsPrescaling: false)
                    == .original
            )
            #expect(
                Animator.frameSizing(imageSize: wide, targetSize: .zero, contentMode: fill, needsPrescaling: false)
                    == .original
            )
        }

        @Test func frameSizingOnlyGrows() {
            typealias FrameSizing = Animator.FrameSizing
            let small = FrameSizing.limited(CGSize(width: 40, height: 40))
            let large = FrameSizing.limited(CGSize(width: 60, height: 60))

            #expect(small.growing(to: large) == large)
            #expect(large.growing(to: small) == nil)
            #expect(large.growing(to: large) == nil)
            #expect(large.growing(to: .pending) == nil)
            #expect(FrameSizing.pending.growing(to: small) == small)
            #expect(small.growing(to: .original) == .original)
            #expect(FrameSizing.original.growing(to: large) == nil)
            #expect(FrameSizing.pending.growing(to: .pending) == nil)
            #expect(small.growing(to: .limited(CGSize(width: 40.5, height: 40.5))) == nil)
        }

        @Test func animatorDownsamplesFramesToTargetSize() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}

            let frame = animator.frame(at: 0)?.kf.cgImage
            #expect(frame?.width == 41)
            #expect(frame?.height == 40, "The short side of the frame should fill the target")
            #expect(!maxSizes.value.isEmpty)
            #expect(!maxSizes.value.contains(nil), "Frames should not be decoded at the original size")
        }

        @Test func animatorDecodesEnoughPixelsToFillTarget() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(
                data: makeAnimatedImageData(size: CGSize(width: 800, height: 200), frameCount: 2),
                imageSize: CGSize(width: 800, height: 200),
                maxSizes: maxSizes,
                size: CGSize(width: 120, height: 120),
                queue: queue
            )

            animator.prepareFramesAsynchronously()
            queue.sync {}

            let frame = animator.frame(at: 0)?.kf.cgImage
            #expect(frame?.width == 480)
            #expect(frame?.height == 120, "The short side of the frame should fill the target")
        }

        @Test func animatorDecodesLargerFramesWhenTargetGrows() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}
            #expect(animator.frame(at: 0)?.kf.cgImage?.width == 41)

            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(animator.currentFrameIndex == 0)
            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 60)
            #expect(animator.frame(at: 1)?.kf.cgImage?.height == 60)

            let decodeCount = maxSizes.value.count
            animator.updateTargetSize(CGSize(width: 20, height: 20), contentMode: fillContentMode)
            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(maxSizes.value.count == decodeCount, "Frames should not be decoded again when they are large enough")
            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 60)
        }

        @Test func animatorReloadsFramesFromCurrentFrame() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}
            for index in 1 ... 4 {
                animator.currentFrameIndex = index
                queue.sync {}
            }
            #expect(animator.frame(at: 0) == nil)

            let decodeCount = maxSizes.value.count
            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(animator.currentFrameIndex == 4)
            #expect(animator.frame(at: 4)?.kf.cgImage?.height == 60)
            #expect(animator.frame(at: 5)?.kf.cgImage?.height == 60)
            #expect(animator.frame(at: 0) == nil, "Frames out of the buffer should not be decoded again")
            #expect(animator.frame(at: 3) == nil, "Frames out of the buffer should not be decoded again")
            #expect(maxSizes.value.count - decodeCount == 2)
        }

        @Test func animatorReleasesFramesOutOfBufferWhenTargetGrows() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}
            animator.currentFrameIndex = 4
            queue.sync {}
            #expect(animator.frame(at: 1) != nil)

            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(animator.frame(at: 1) == nil, "Frames out of the buffer should be released")
            #expect(animator.frame(at: 5)?.kf.cgImage?.height == 60)
        }

        @Test func animatorDoesNotDecodePurgedFramesWhenTargetGrows() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}
            animator.purgeFrames()
            queue.sync {}

            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 60)
            #expect(animator.frame(at: 1) == nil, "Purged frames should stay purged")
        }

        @Test func animatorDoesNotReloadFramesSetUpForNewTarget() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)

            queue.suspend()
            animator.prepareFramesAsynchronously()
            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.resume()
            queue.sync {}

            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 60)
            #expect(maxSizes.value.count == 2, "Frames should be decoded once")
        }

        @MainActor
        @Test func animatorAsksToDisplayReloadedCurrentFrame() async throws {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)
            let delegate = ReloadRecordingAnimatorDelegate()
            animator.delegate = delegate

            animator.prepareFramesAsynchronously()
            queue.sync {}
            delegate.reloadCount = 0

            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            let reloaded = try await waitUntil(timeout: 3) { delegate.reloadCount > 0 }
            #expect(reloaded, "Current frame reloaded")

            #expect(animator.frame(at: animator.currentFrameIndex)?.kf.cgImage?.height == 60)
        }

        @Test func animatorDoesNotDecodeFramesUntilTargetHasArea() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 0, height: 1), queue: queue)

            animator.prepareFramesAsynchronously()
            queue.sync {}

            #expect(animator.frameSizing == .pending)
            #expect(maxSizes.value.count == 0)
            #expect(animator.frame(at: 0) == nil)
            #expect(animator.loopDuration > 0)

            animator.updateTargetSize(CGSize(width: 40, height: 40), contentMode: fillContentMode)
            queue.sync {}

            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 40)
            #expect(!maxSizes.value.contains(nil), "Frames should not be decoded at the original size")
        }

        @Test func animatorFillsInitialBufferAfterConsecutiveLayoutChanges() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(
                data: makeAnimatedImageData(size: CGSize(width: 100, height: 100), frameCount: 2),
                imageSize: CGSize(width: 100, height: 100),
                maxSizes: maxSizes,
                size: .zero,
                queue: queue
            )
            animator.prepareFramesAsynchronously()
            queue.sync {}

            queue.suspend()
            animator.updateTargetSize(CGSize(width: 40, height: 40), contentMode: fillContentMode)
            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.resume()
            queue.sync {}

            #expect(animator.frame(at: 0)?.kf.cgImage?.height == 60)
            #expect(animator.frame(at: 1)?.kf.cgImage?.height == 60)
            #expect(maxSizes.value.count == 2)
        }

        @Test func cancelledAnimatorStopsAnActivePreloadBatch() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let cancellingAnimator = LockIsolated<Animator?>(nil)
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(
                maxSizes: maxSizes,
                size: CGSize(width: 40, height: 40),
                queue: queue,
                framePreloadCount: 3,
                onFrame: { cancellingAnimator.value?.cancel() }
            )
            animator.prepareFramesAsynchronously()
            queue.sync {}
            let initialDecodeCount = maxSizes.value.count
            cancellingAnimator.setValue(animator)
            defer { cancellingAnimator.setValue(nil) }

            animator.currentFrameIndex = 4
            queue.sync {}

            #expect(maxSizes.value.count - initialDecodeCount == 1, "Only the frame in flight should finish after cancellation")
        }

        @Test func animatorWithoutPrescalingDecodesOriginalFrames() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(maxSizes: maxSizes, size: CGSize(width: 40, height: 40), queue: queue)
            animator.needsPrescaling = false

            animator.prepareFramesAsynchronously()
            queue.sync {}

            #expect(animator.frameSizing == .original)
            #expect(animator.frame(at: 0)?.kf.cgImage?.width == 365)
            #expect(!maxSizes.value.isEmpty)
            #expect(maxSizes.value.compactMap { $0 } == [])

            let decodeCount = maxSizes.value.count
            animator.updateTargetSize(CGSize(width: 20, height: 20), contentMode: fillContentMode)
            animator.updateTargetSize(.zero, contentMode: fillContentMode)
            queue.sync {}

            #expect(maxSizes.value.count == decodeCount)
        }

        @Test func cancelledAnimatorStopsDecodingFrames() {
            let maxSizes = LockIsolated<[CGSize?]>([])
            let cancellingAnimator = LockIsolated<Animator?>(nil)
            let queue = DispatchQueue(label: "com.adapty.KingfisherTests.AnimatorPreload")
            let animator = makeAnimator(
                maxSizes: maxSizes,
                size: CGSize(width: 40, height: 40),
                queue: queue,
                onFrame: { cancellingAnimator.value?.cancel() }
            )
            cancellingAnimator.setValue(animator)
            defer { cancellingAnimator.setValue(nil) }

            animator.prepareFramesAsynchronously()
            queue.sync {}

            #expect(maxSizes.value.count == 1, "No frame should be decoded after the animator is cancelled")

            animator.updateTargetSize(CGSize(width: 60, height: 60), contentMode: fillContentMode)
            queue.sync {}

            #expect(maxSizes.value.count == 1, "No frame should be decoded after the animator is cancelled")
        }

        private func makeAnimator(
            data: Data = testImageGIFData,
            imageSize: CGSize = CGSize(width: 365, height: 360),
            maxSizes: LockIsolated<[CGSize?]>,
            size: CGSize,
            queue: DispatchQueue,
            framePreloadCount: Int = 1,
            onFrame: (@Sendable () -> Void)? = nil
        ) -> Animator {
            let source = CGImageSourceCreateWithData(data as CFData, nil)!
            let frameSource = RecordingFrameSource(
                base: CGImageFrameSource(data: nil, imageSource: source, options: nil),
                maxSizes: maxSizes,
                onFrame: onFrame
            )
            return Animator(
                frameSource: frameSource,
                contentMode: fillContentMode,
                size: size,
                imageSize: imageSize,
                imageScale: 1,
                framePreloadCount: framePreloadCount,
                repeatCount: .infinite,
                preloadQueue: queue
            )
        }

        private func makeAnimatedImageData(size: CGSize, frameCount: Int) -> Data {
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, frameCount, nil)!
            let context = CGContext(
                data: nil,
                width: Int(size.width),
                height: Int(size.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            for index in 0 ..< frameCount {
                context.setFillColor(red: CGFloat(index % 2), green: 0, blue: 1, alpha: 1)
                context.fill(CGRect(origin: .zero, size: size))
                CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            }
            CGImageDestinationFinalize(destination)
            return data as Data
        }
    }
}

// MARK: - AnimatedImageViewLayoutTests

extension KingfisherAnimatedImageTests {
    @Suite("AnimatedImageView layout", .serialized)
    @MainActor
    struct Layout {
        @Test func animatedImageViewInheritsAllInitializers() {
            let image = testImage
            let frame = CGRect(x: 0, y: 0, width: 40, height: 40)

            #expect(AnimatedImageView().frame == .zero)
            #expect(AnimatedImageView(frame: frame).frame == frame)
            #expect(AnimatedImageView(image: image).image === image)
            #expect(AnimatedImageView(image: image, highlightedImage: nil).image === image)
        }

        @Test func animatedImageViewFollowsLayoutWithoutRebuildingAnimator() throws {
            let imageView = AnimatedImageView()
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            defer { imageView.image = nil }

            let animator = imageView.animator
            #expect(animator != nil)
            #expect(animator?.frameSizing == .pending)

            layout(imageView, size: CGSize(width: 40, height: 40))
            guard case let .limited(small)? = imageView.animator?.frameSizing else {
                Issue.record("Frames should be limited to the view size")
                return
            }

            layout(imageView, size: CGSize(width: 60, height: 60))
            guard case let .limited(large)? = imageView.animator?.frameSizing else {
                Issue.record("Frames should be limited to the view size")
                return
            }
            #expect(large.width > small.width)

            layout(imageView, size: CGSize(width: 20, height: 20))
            #expect(imageView.animator?.frameSizing == .limited(large))

            imageView.contentMode = .center
            #expect(imageView.animator?.frameSizing == .original)
            #expect(animator === imageView.animator, "Layout should not restart the animation")
        }

        @Test func animatedImageViewWithoutPrescalingIgnoresLayout() {
            let imageView = AnimatedImageView()
            imageView.needsPrescaling = false
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            defer { imageView.image = nil }

            let animator = imageView.animator
            #expect(animator?.frameSizing == .original)

            layout(imageView, size: CGSize(width: 40, height: 40))
            layout(imageView, size: CGSize(width: 60, height: 60))

            #expect(imageView.animator?.frameSizing == .original)
            #expect(animator === imageView.animator)
        }

        @Test func replacingImageCancelsPreviousAnimator() {
            let imageView = AnimatedImageView()
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            let animator = imageView.animator
            #expect(animator?.isCancelled == false)

            imageView.image = nil

            #expect(animator?.isCancelled == true)
        }

        @Test func layoutDoesNotRestartStoppedAnimation() {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            let host = UIViewController()
            window.rootViewController = host
            window.makeKeyAndVisible()

            let imageView = AnimatedImageView()
            host.view.addSubview(imageView)
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            defer { imageView.image = nil }
            #expect(imageView.isAnimating)

            imageView.stopAnimating()
            layout(imageView, size: CGSize(width: 40, height: 40))

            #expect(!imageView.isAnimating)
        }

        @Test func playingViewLeavesPendingSizingWithoutLayoutSubviews() async throws {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            let host = UIViewController()
            window.rootViewController = host
            window.makeKeyAndVisible()

            let imageView = LayoutSkippingAnimatedImageView()
            host.view.addSubview(imageView)
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            defer { imageView.image = nil }
            #expect(imageView.animator?.frameSizing == .pending)

            layout(imageView, size: CGSize(width: 40, height: 40))
            let sized = try await waitUntil(timeout: 3) { imageView.animator?.frameSizing != .pending }
            #expect(sized)
        }

        private func layout(_ view: UIView, size: CGSize) {
            view.frame = CGRect(origin: .zero, size: size)
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
    }
}

// MARK: - AnimatedImageViewBackgroundPurgeTests

extension KingfisherAnimatedImageTests {
    @Suite("AnimatedImageView background purge", .serialized)
    @MainActor
    struct BackgroundPurge {
        @Test func purgeFramesOnBackgroundStopsAnimation() async throws {
            let imageView = AnimatedImageView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
            imageView.purgeFramesOnBackground = true
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )

            imageView.startAnimating()
            #expect(imageView.isAnimating)

            NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
            try await Task.sleep(nanoseconds: 50_000_000)

            #expect(!imageView.isAnimating)
        }

        @Test func purgeFramesOnBackgroundCanResumeOnForegroundWhenViewAttached() async throws {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            let host = UIViewController()
            window.rootViewController = host
            window.makeKeyAndVisible()

            let imageView = AnimatedImageView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
            imageView.purgeFramesOnBackground = true
            imageView.image = KingfisherWrapper<KFCrossPlatformImage>.animatedImage(
                data: testImageGIFData,
                options: .init(scale: 1, duration: 0, preloadAll: false, onlyFirstFrame: false)
            )
            host.view.addSubview(imageView)

            imageView.startAnimating()
            #expect(imageView.isAnimating)

            NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(!imageView.isAnimating)

            NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(imageView.isAnimating)
        }
    }
}

// MARK: - Helpers

@MainActor
private final class ReloadRecordingAnimatorDelegate: AnimatorDelegate {
    var reloadCount = 0

    func animator(_: AnimatedImageView.Animator, didPlayAnimationLoops _: UInt) {}

    func animatorDidReloadCurrentFrame(_: AnimatedImageView.Animator) {
        reloadCount += 1
    }
}

private final class LayoutSkippingAnimatedImageView: AnimatedImageView {
    override func layoutSubviews() {}
}

private struct RecordingFrameSource: ImageFrameSource {
    let base: CGImageFrameSource
    let maxSizes: LockIsolated<[CGSize?]>
    let onFrame: (@Sendable () -> Void)?

    var data: Data? { base.data }
    var frameCount: Int { base.frameCount }

    func frame(at index: Int, maxSize: CGSize?) -> CGImage? {
        maxSizes.withValue { $0.append(maxSize) }
        onFrame?()
        return base.frame(at: index, maxSize: maxSize)
    }

    func duration(at index: Int) -> TimeInterval {
        base.duration(at: index)
    }
}

private final class LockIsolated<Value>: @unchecked Sendable {
    private var _value: Value
    private let lock = NSRecursiveLock()

    init(_ value: Value) {
        _value = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func withValue<T>(_ operation: (inout Value) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation(&_value)
    }

    func setValue(_ newValue: Value) {
        withValue { $0 = newValue }
    }
}

/// Polls `condition` on the main actor until it holds or `timeout` (seconds) passes.
@MainActor
private func waitUntil(timeout: TimeInterval, _ condition: @MainActor () -> Bool) async throws -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        guard Date() < deadline else {
            // Another suite can hold the main thread past the deadline. Let the work it delayed
            // (`DispatchQueue.main.async` from the animator) run before giving up.
            try await Task.sleep(nanoseconds: 50_000_000)
            return condition()
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    return true
}

private extension UIImage {
    static func from(color: UIColor, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

// MARK: - Fixtures

/// Stands in for upstream `testImage`: a 64x64 opaque image.
private var testImage: UIImage { UIImage.from(color: .red, size: CGSize(width: 64, height: 64)) }

/// Stands in for upstream `dancing-banana.gif`: a 365x360 canvas, 8 frames of 100 ms, infinite loop.
/// Frame rects, transparency and disposal methods follow the upstream file, so frames 1...7 are
/// partial and have to be composited over the canvas.
private let testImageGIFData: Data = GIFEncoder.encode(
    width: 365,
    height: 360,
    loops: true,
    frames: [
        (0, 0, 365, 360, 2),
        (54, 51, 228, 301, 2),
        (13, 8, 320, 345, 2),
        (62, 19, 289, 334, 2),
        (93, 64, 224, 288, 2),
        (93, 51, 228, 301, 2),
        (43, 7, 320, 345, 2),
        (27, 18, 288, 334, 1),
    ].enumerated().map { index, rect in
        GIFEncoder.Frame(x: rect.0, y: rect.1, width: rect.2, height: rect.3, disposal: rect.4, delay: 10) { x, y in
            // Blocks of 3 colors with transparent holes, shifted on every frame.
            if (x / 23 + y / 19 + index) % 4 == 0 { return 0 }
            return UInt8((x / 17 + y / 13 + index) % 3 + 1)
        }
    }
)

/// Stands in for upstream `single-frame.gif`: a 120x64 GIF with one opaque frame.
private let testImageSingleFrameGIFData: Data = GIFEncoder.encode(
    width: 120,
    height: 64,
    loops: false,
    frames: [
        GIFEncoder.Frame(x: 0, y: 0, width: 120, height: 64, disposal: 0, delay: 0) { x, y in
            UInt8((x / 10 + y / 8) % 3 + 1)
        },
    ]
)

/// A minimal GIF89a writer with a 4-entry palette where index 0 is transparent. LZW codes stay
/// 3 bits wide: a clear code goes before every pair of pixels, so the table never grows.
private enum GIFEncoder {
    struct Frame {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let disposal: UInt8
        /// Hundredths of a second.
        let delay: UInt16
        /// Palette index of the pixel at frame-local coordinates.
        let pixel: (Int, Int) -> UInt8
    }

    static func encode(width: Int, height: Int, loops: Bool, frames: [Frame]) -> Data {
        var data = Data("GIF89a".utf8)
        data.append(uint16: width)
        data.append(uint16: height)
        data.append(contentsOf: [0x91, 0, 0]) // Global color table of 4 entries, background 0.
        data.append(contentsOf: [
            0, 0, 0, // transparent
            255, 0, 0,
            0, 255, 0,
            0, 0, 255,
        ])
        if loops {
            data.append(contentsOf: [0x21, 0xFF, 0x0B])
            data.append(contentsOf: Array("NETSCAPE2.0".utf8))
            data.append(contentsOf: [0x03, 0x01, 0x00, 0x00, 0x00])
        }
        for frame in frames {
            data.append(contentsOf: [0x21, 0xF9, 0x04, (frame.disposal << 2) | 0x01])
            data.append(uint16: Int(frame.delay))
            data.append(contentsOf: [0x00, 0x00]) // Transparent index 0, terminator.

            data.append(0x2C)
            data.append(uint16: frame.x)
            data.append(uint16: frame.y)
            data.append(uint16: frame.width)
            data.append(uint16: frame.height)
            data.append(0x00)

            data.append(0x02) // LZW minimum code size.
            let encoded = lzw(frame)
            var offset = 0
            while offset < encoded.count {
                let length = min(255, encoded.count - offset)
                data.append(UInt8(length))
                data.append(contentsOf: encoded[offset ..< offset + length])
                offset += length
            }
            data.append(0x00)
        }
        data.append(0x3B)
        return data
    }

    private static func lzw(_ frame: Frame) -> [UInt8] {
        let clear: UInt32 = 4
        let end: UInt32 = 5
        var bytes: [UInt8] = []
        var buffer: UInt32 = 0
        var bitCount = 0

        func write(_ code: UInt32) {
            buffer |= code << bitCount
            bitCount += 3
            while bitCount >= 8 {
                bytes.append(UInt8(buffer & 0xFF))
                buffer >>= 8
                bitCount -= 8
            }
        }

        var index = 0
        for y in 0 ..< frame.height {
            for x in 0 ..< frame.width {
                if index % 2 == 0 { write(clear) }
                write(UInt32(frame.pixel(x, y)))
                index += 1
            }
        }
        write(end)
        if bitCount > 0 { bytes.append(UInt8(buffer & 0xFF)) }
        return bytes
    }
}

private extension Data {
    mutating func append(uint16 value: Int) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }
}

#endif
