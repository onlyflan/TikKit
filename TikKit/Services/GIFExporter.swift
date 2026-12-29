import AVFoundation
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct GIFExportConfig: Equatable {
    var startTime: Double = 0
    var endTime: Double = 3
    var fps: Int = 12
    var maxDimension: CGFloat = 480
    var speed: Double = 1.0
    var boomerang: Bool = false
    var removeBackground: Bool = false
    var cutoutBorderWidth: CGFloat = 6
    var cutoutBorderColor: StickerBorderColor = .white
    var captionText: String = ""
    var captionAtTop: Bool = false
}

struct GIFExportResult {
    let fileURL: URL
    let data: Data
    let frameCount: Int
    let fileSizeBytes: Int
    let hasTransparency: Bool
}

enum GIFExportError: LocalizedError {
    case invalidRange
    case destinationCreationFailed
    case noFramesExtracted
    case cutoutSubjectNotFound
    case finalizationFailed

    var errorDescription: String? {
        switch self {
        case .invalidRange:
            return "Khoảng thời gian cắt video không hợp lệ."
        case .destinationCreationFailed:
            return "Không thể khởi tạo file GIF."
        case .noFramesExtracted:
            return "Không thể trích xuất khung hình từ video."
        case .cutoutSubjectNotFound:
            return "AI không nhận diện được chủ thể rõ ràng trong đoạn video này để tách nền."
        case .finalizationFailed:
            return "Đóng gói file GIF thất bại."
        }
    }
}

enum GIFExporter {
    static func export(
        videoURL: URL,
        config: GIFExportConfig,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> GIFExportResult {
        let clipDuration = config.endTime - config.startTime
        guard clipDuration >= 0.2 else {
            throw GIFExportError.invalidRange
        }

        let effectiveDimension = config.removeBackground
            ? min(config.maxDimension, 480)
            : config.maxDimension

        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.025, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.025, preferredTimescale: 600)
        generator.maximumSize = CGSize(width: effectiveDimension, height: effectiveDimension)

        let effectiveFPS = max(5, min(config.removeBackground ? 15 : 24, config.fps))
        let maxDuration = config.removeBackground ? 4.0 : 12.0
        let clampedDuration = min(clipDuration, maxDuration)
        let rawFrameCount = max(2, Int((clampedDuration / config.speed) * Double(effectiveFPS)))
        let maxAllowedFrames = config.removeBackground ? 48 : 140
        let frameCount = min(rawFrameCount, maxAllowedFrames)

        var sampleTimes: [CMTime] = []
        sampleTimes.reserveCapacity(frameCount)
        for i in 0..<frameCount {
            let progress = frameCount > 1 ? Double(i) / Double(frameCount - 1) : 0
            let seconds = config.startTime + progress * clampedDuration
            sampleTimes.append(CMTime(seconds: seconds, preferredTimescale: 600))
        }

        var extractedFrames: [CGImage] = []
        extractedFrames.reserveCapacity(frameCount)

        let trimmedCaption = config.captionText.trimmingCharacters(in: .whitespacesAndNewlines)

        for (idx, time) in sampleTimes.enumerated() {
            if let rawCG = try? await generator.image(at: time).image {
                let processedCG: CGImage?
                if config.removeBackground {
                    processedCG = try? AIStickerProcessor.cutoutFrameForGIF(
                        rawCG,
                        borderWidth: config.cutoutBorderWidth,
                        borderColor: config.cutoutBorderColor
                    )
                } else {
                    processedCG = rawCG
                }

                if let frameCG = processedCG {
                    if !trimmedCaption.isEmpty,
                       let annotated = renderCaption(
                        trimmedCaption,
                        atTop: config.captionAtTop,
                        preserveAlpha: config.removeBackground,
                        onto: frameCG
                       ) {
                        extractedFrames.append(annotated)
                    } else {
                        extractedFrames.append(frameCG)
                    }
                }
            }
            let extractProgress = Double(idx + 1) / Double(sampleTimes.count) * 0.78
            onProgress(extractProgress)
        }

        guard !extractedFrames.isEmpty else {
            throw config.removeBackground ? GIFExportError.cutoutSubjectNotFound : GIFExportError.noFramesExtracted
        }

        var finalFrames = extractedFrames
        if config.boomerang && extractedFrames.count > 2 {
            let reversedMiddle = extractedFrames.dropFirst().dropLast().reversed()
            finalFrames.append(contentsOf: reversedMiddle)
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_gif_\(UUID().uuidString).gif")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            finalFrames.count,
            nil
        ) else {
            throw GIFExportError.destinationCreationFailed
        }

        let fileProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)

        let frameDelay = max(0.03, (clampedDuration / config.speed) / Double(extractedFrames.count))
        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ]
        ]

        for (idx, frame) in finalFrames.enumerated() {
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
            let encodeProgress = 0.78 + (Double(idx + 1) / Double(finalFrames.count) * 0.22)
            onProgress(encodeProgress)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw GIFExportError.finalizationFailed
        }

        let data = try Data(contentsOf: outputURL)
        return GIFExportResult(
            fileURL: outputURL,
            data: data,
            frameCount: finalFrames.count,
            fileSizeBytes: data.count,
            hasTransparency: config.removeBackground
        )
    }

    private static func renderCaption(
        _ text: String,
        atTop: Bool,
        preserveAlpha: Bool,
        onto cgImage: CGImage
    ) -> CGImage? {
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = !preserveAlpha

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let uiImage = renderer.image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: size))

            let fontSize = max(18, min(size.width, size.height) * 0.085)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
                .foregroundColor: UIColor.white,
                .strokeColor: UIColor.black,
                .strokeWidth: -5.0,
                .paragraphStyle: paragraph
            ]

            let horizontalPadding = size.width * 0.06
            let maxWidth = size.width - horizontalPadding * 2
            let attributed = NSAttributedString(string: text, attributes: attributes)
            let textBounds = attributed.boundingRect(
                with: CGSize(width: maxWidth, height: size.height * 0.4),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )

            let verticalMargin = size.height * 0.06
            let yPos: CGFloat = atTop
                ? verticalMargin
                : max(verticalMargin, size.height - textBounds.height - verticalMargin)

            let drawRect = CGRect(
                x: horizontalPadding,
                y: yPos,
                width: maxWidth,
                height: ceil(textBounds.height) + 4
            )
            attributed.draw(in: drawRect)
        }

        return uiImage.cgImage
    }
}
