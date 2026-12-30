import XCTest
@testable import TikKit

final class StudioConfigTests: XCTestCase {
    func testMediaCropPresetRects() {
        let landscape = CGSize(width: 1600, height: 900)
        XCTAssertEqual(MediaCropPreset.original.cropRect(for: landscape), CGRect(x: 0, y: 0, width: 1600, height: 900))
        XCTAssertEqual(MediaCropPreset.square.cropRect(for: landscape), CGRect(x: 350, y: 0, width: 900, height: 900))
        XCTAssertEqual(MediaCropPreset.fourThree.cropRect(for: landscape), CGRect(x: 200, y: 0, width: 1200, height: 900))

        let portrait = CGSize(width: 1000, height: 2000)
        let sq = MediaCropPreset.square.cropRect(for: portrait)
        XCTAssertEqual(sq, CGRect(x: 0, y: 500, width: 1000, height: 1000))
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

    func testMemeCaptionStyleContrastingStroke() {
        var style = MemeCaptionStyle(text: "  Hello Meme  ", color: .white)
        XCTAssertEqual(style.trimmedText, "Hello Meme")
        XCTAssertEqual(style.strokeUIColor, .black)

        style.color = .black
        XCTAssertEqual(style.strokeUIColor, .white)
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
}
