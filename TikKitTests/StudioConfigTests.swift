import CoreGraphics
import UIKit
import XCTest
@testable import TikKit

final class StudioConfigTests: XCTestCase {
    func testMediaCropPresetRects() {
        let landscape = CGSize(width: 1600, height: 900)
        XCTAssertEqual(MediaCropPreset.original.cropRect(for: landscape), CGRect(x: 0, y: 0, width: 1600, height: 900))
        XCTAssertEqual(MediaCropPreset.square.cropRect(for: landscape), CGRect(x: 350, y: 0, width: 900, height: 900))
        XCTAssertEqual(MediaCropPreset.fourThree.cropRect(for: landscape), CGRect(x: 200, y: 0, width: 1200, height: 900))
        XCTAssertEqual(MediaCropPreset.widescreen.cropRect(for: landscape), CGRect(x: 0, y: 0, width: 1600, height: 900))

        let portrait = CGSize(width: 1000, height: 2000)
        let sq = MediaCropPreset.square.cropRect(for: portrait)
        XCTAssertEqual(sq, CGRect(x: 0, y: 500, width: 1000, height: 1000))

        let story = MediaCropPreset.story.cropRect(for: CGSize(width: 1080, height: 1920))
        XCTAssertEqual(story, CGRect(x: 0, y: 0, width: 1080, height: 1920))

        let wideFromSquare = MediaCropPreset.widescreen.cropRect(for: CGSize(width: 1600, height: 1600))
        XCTAssertEqual(wideFromSquare.width, 1600, accuracy: 1)
        XCTAssertEqual(wideFromSquare.height, 900, accuracy: 1)
    }

    func testMediaRotationAndTransformGeometry() throws {
        var transform = MediaTransform.identity
        XCTAssertTrue(transform.isIdentity)
        XCTAssertNil(transform.summaryLabel)

        transform.rotateRight()
        XCTAssertEqual(transform.rotation, .deg90)
        XCTAssertTrue(transform.rotation.swapsDimensions)
        XCTAssertEqual(transform.transformedSize(for: CGSize(width: 400, height: 200)), CGSize(width: 200, height: 400))

        transform.rotateRight()
        XCTAssertEqual(transform.rotation, .deg180)
        XCTAssertFalse(transform.rotation.swapsDimensions)

        transform.rotateRight()
        XCTAssertEqual(transform.rotation, .deg270)
        XCTAssertTrue(transform.rotation.swapsDimensions)

        transform.rotateRight()
        XCTAssertEqual(transform.rotation, .deg0)
        XCTAssertTrue(transform.isIdentity)

        transform.rotateLeft()
        XCTAssertEqual(transform.rotation, .deg270)
        transform.toggleFlipHorizontal()
        XCTAssertEqual(transform.summaryLabel, "270° • Lật ngang")

        transform.reset()
        XCTAssertTrue(transform.isIdentity)
    }

    func testMediaTransformPixelRotationAndFlip() throws {
        // Create a 4x2 test image with a bright red pixel at top-left (0, 0) and black elsewhere.
        let srcCG = try makeTestCGImage(width: 4, height: 2, redPixelAt: (0, 0))

        // 90° clockwise: 4x2 becomes 2x4, and top-left (0, 0) moves to top-right (1, 0).
        let rot90 = MediaTransform(rotation: .deg90).apply(to: srcCG)
        XCTAssertEqual(rot90.width, 2)
        XCTAssertEqual(rot90.height, 4)
        XCTAssertTrue(isRedPixel(in: rot90, x: 1, y: 0))
        XCTAssertFalse(isRedPixel(in: rot90, x: 0, y: 0))

        // 90° clockwise + flip horizontal: top-right (1, 0) mirrors back to top-left (0, 0).
        let rot90FlipH = MediaTransform(rotation: .deg90, flipHorizontal: true).apply(to: srcCG)
        XCTAssertEqual(rot90FlipH.width, 2)
        XCTAssertEqual(rot90FlipH.height, 4)
        XCTAssertTrue(isRedPixel(in: rot90FlipH, x: 0, y: 0))

        // 180° rotation: top-left (0, 0) moves to bottom-right (3, 1).
        let rot180 = MediaTransform(rotation: .deg180).apply(to: srcCG)
        XCTAssertEqual(rot180.width, 4)
        XCTAssertEqual(rot180.height, 2)
        XCTAssertTrue(isRedPixel(in: rot180, x: 3, y: 1))
    }

    func testMediaColorFiltersProduceValidImages() throws {
        let srcCG = try makeTestCGImage(width: 16, height: 12, redPixelAt: (4, 4))
        for filter in MediaColorFilter.allCases {
            let outCG = filter.apply(to: srcCG)
            XCTAssertEqual(outCG.width, 16, "Filter \(filter.rawValue) changed width")
            XCTAssertEqual(outCG.height, 12, "Filter \(filter.rawValue) changed height")
        }
    }

    func testVideoTransformClampingAndEvenRenderSize() {
        let range = VideoTransformService.clampedRange(start: -2, end: 50, duration: 12.5)
        XCTAssertEqual(range.start, 0, accuracy: 0.001)
        XCTAssertEqual(range.end, 12.5, accuracy: 0.001)

        // Typical portrait iPhone video: naturalSize 1920x1080 with 90° preferredTransform -> display 1080x1920.
        let portraitPreferred = CGAffineTransform(rotationAngle: .pi / 2)
        let uprightSize = VideoTransformService.evenRenderSize(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: portraitPreferred,
            mediaTransform: .identity
        )
        XCTAssertEqual(uprightSize, CGSize(width: 1080, height: 1920))

        // Rotating 90° further swaps it to landscape 1920x1080.
        let rotatedSize = VideoTransformService.evenRenderSize(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: portraitPreferred,
            mediaTransform: MediaTransform(rotation: .deg90)
        )
        XCTAssertEqual(rotatedSize, CGSize(width: 1920, height: 1080))

        // Odd dimensions get floored to even integers for H.264 compatibility.
        let evenCheck = VideoTransformService.evenRenderSize(
            naturalSize: CGSize(width: 721, height: 1281),
            preferredTransform: .identity,
            mediaTransform: .identity
        )
        XCTAssertEqual(Int(evenCheck.width) % 2, 0)
        XCTAssertEqual(Int(evenCheck.height) % 2, 0)
    }

    func testGIFPlaybackModeAndBoomerangCompatibility() {
        var config = GIFExportConfig()
        XCTAssertEqual(config.playbackMode, .normal)
        XCTAssertFalse(config.boomerang)

        config.boomerang = true
        XCTAssertEqual(config.playbackMode, .boomerang)

        config.playbackMode = .reverse
        XCTAssertFalse(config.boomerang)
        XCTAssertEqual(config.playbackMode, .reverse)
    }

    func testSubjectDetectionHitTesting() {
        // 4x4 label map: instance 1 in top-left quadrant, instance 2 in bottom-right quadrant
        let labels: [UInt8] = [
            1, 1, 0, 0,
            1, 1, 0, 0,
            0, 0, 2, 2,
            0, 0, 2, 2
        ]
        let detection = SubjectDetectionResult(
            instances: [
                DetectedSubjectInstance(id: 1, normalizedBounds: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)),
                DetectedSubjectInstance(id: 2, normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
            ],
            maskWidth: 4,
            maskHeight: 4,
            labelMap: labels
        )

        XCTAssertEqual(detection.instanceID(atNormalizedPoint: CGPoint(x: 0.2, y: 0.2)), 1)
        XCTAssertEqual(detection.instanceID(atNormalizedPoint: CGPoint(x: 0.8, y: 0.8)), 2)
        XCTAssertNil(detection.instanceID(atNormalizedPoint: CGPoint(x: 0.9, y: 0.1)))
    }

    func testMemeCaptionStyleContrastingStrokeAndOptions() {
        var style = MemeCaptionStyle(text: "  Hello Meme  ", color: .white)
        XCTAssertEqual(style.trimmedText, "Hello Meme")
        XCTAssertEqual(style.strokeUIColor, .black)
        XCTAssertTrue(style.hasAnyText)

        style.color = .black
        XCTAssertEqual(style.strokeUIColor, .white)

        style.topText = "  top line  "
        style.uppercase = true
        style.backgroundStyle = .darkPill
        XCTAssertEqual(style.displayText, "HELLO MEME")
        XCTAssertEqual(style.displayTopText, "TOP LINE")
        XCTAssertNotNil(style.backgroundStyle.uiColor)
    }

    func testAudioFadeClampingAndSanitization() {
        let ok = AudioExportService.clampFadeDurations(duration: 10, fadeIn: 1.5, fadeOut: 2.0)
        XCTAssertEqual(ok.fadeIn, 1.5, accuracy: 0.001)
        XCTAssertEqual(ok.fadeOut, 2.0, accuracy: 0.001)

        let clamped = AudioExportService.clampFadeDurations(duration: 2.0, fadeIn: 2.0, fadeOut: 2.0)
        XCTAssertEqual(clamped.fadeIn, 1.0, accuracy: 0.001)
        XCTAssertEqual(clamped.fadeOut, 1.0, accuracy: 0.001)

        let sanitized = AudioExportService.sanitizeFileName("Nhạc/Hay: Nhất*2026?")
        XCTAssertFalse(sanitized.contains("/"))
        XCTAssertFalse(sanitized.contains(":"))
        XCTAssertFalse(sanitized.contains("*"))
        XCTAssertFalse(sanitized.contains("?"))
    }

    // MARK: - Helpers

    private func makeTestCGImage(width: Int, height: Int, redPixelAt target: (Int, Int)) throws -> CGImage {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                pixels[offset + 3] = 255 // opaque alpha
            }
        }
        let targetOffset = target.1 * bytesPerRow + target.0 * 4
        pixels[targetOffset] = 255 // R
        pixels[targetOffset + 1] = 0 // G
        pixels[targetOffset + 2] = 0 // B
        pixels[targetOffset + 3] = 255 // A

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        return try XCTUnwrap(ctx.makeImage())
    }

    private func isRedPixel(in cgImage: CGImage, x: Int, y: Int) -> Bool {
        let width = cgImage.width
        let height = cgImage.height
        guard x >= 0, x < width, y >= 0, y < height else { return false }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let offset = y * bytesPerRow + x * 4
        let r = pixels[offset]
        let g = pixels[offset + 1]
        let b = pixels[offset + 2]
        return r > 200 && g < 50 && b < 50
    }
}
