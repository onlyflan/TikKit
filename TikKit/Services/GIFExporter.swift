import AVFoundation
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum AnimatedOutputFormat: String, CaseIterable, Identifiable {
    case gif = "GIF"
    case apng = "APNG"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .gif: return "gif"
        case .apng: return "png"
        }
    }

    var utType: UTType {
        switch self {
        case .gif: return .gif
        case .apng: return .png
        }
    }
}

enum GIFFileSizeLimit: Int, CaseIterable, Identifiable {
    case unlimited = 0
    case fiveMB = 5
    case eightMB = 8

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .unlimited: return "Tự động"
        case .fiveMB: return "< 5 MB"
        case .eightMB: return "< 8 MB"
        }
    }

    var maxBytes: Int? {
        rawValue > 0 ? rawValue * 1024 * 1024 : nil
    }
}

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
    var outputFormat: AnimatedOutputFormat = .gif
    var sizeLimit: GIFFileSizeLimit = .unlimited
}

struct GIFExportResult {
    let fileURL: URL
    let data: Data
    let frameCount: Int
    let fileSizeBytes: Int
    let hasTransparency: Bool
    let outputFormat: AnimatedOutputFormat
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
            return "Không thể khởi tạo file ảnh động."
        case .noFramesExtracted:
            return "Không thể trích xuất khung hình từ video."
        case .cutoutSubjectNotFound:
            return "AI không nhận diện được chủ thể rõ ràng trong đoạn video này để tách nền."
        case .finalizationFailed:
            return "Đóng gói file ảnh động thất bại."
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

        return try await Task.detached(priority: .userInitiated) {
            let maxAttempts = config.sizeLimit.maxBytes != nil ? 3 : 1
            var currentDimension = config.removeBackground ? min(config.maxDimension, 480) : config.maxDimension
            var currentFPS = config.fps

            var lastResult: GIFExportResult?

            for attempt in 0..<maxAttempts {
                try Task.checkCancellation()
                let result = try await renderPass(
                    videoURL: videoURL,
                    config: config,
                    effectiveDimension: currentDimension,
                    requestedFPS: currentFPS,
                    onProgress: { progress in
                        let scaled = (Double(attempt) + progress) / Double(maxAttempts)
                        onProgress(min(0.99, attempt == 0 && maxAttempts == 1 ? progress : scaled))
                    }
                )
                lastResult = result

                guard let limitBytes = config.sizeLimit.maxBytes,
                      result.fileSizeBytes > limitBytes,
                      attempt < maxAttempts - 1 else {
                    onProgress(1.0)
                    return result
                }

                // Clean oversized temporary file before retrying with smaller dimensions/FPS
                try? FileManager.default.removeItem(at: result.fileURL)
                currentDimension = max(220, (currentDimension * 0.75).rounded())
                currentFPS = max(6, min(currentFPS, attempt == 0 ? 10 : 8))
            }

            onProgress(1.0)
            if let lastResult {
                return lastResult
            }
            throw GIFExportError.finalizationFailed
        }.value
    }

    private static func renderPass(
        videoURL: URL,
        config: GIFExportConfig,
        effectiveDimension: CGFloat,
        requestedFPS: Int,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> GIFExportResult {
        let clipDuration = config.endTime - config.startTime
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.025, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.025, preferredTimescale: 600)
        generator.maximumSize = CGSize(width: effectiveDimension, height: effectiveDimension)

        let effectiveFPS = max(5, min(config.removeBackground ? 15 : 24, requestedFPS))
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

        let trimmedCaption = config.captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let estimatedDelay = max(0.03, (clampedDuration / config.speed) / Double(max(1, frameCount)))

        if config.boomerang {
            // Boomerang requires random reverse access so buffer frames in memory.
            var extractedFrames: [CGImage] = []
            extractedFrames.reserveCapacity(frameCount)

            for (idx, time) in sampleTimes.enumerated() {
                try Task.checkCancellation()
                if let frame = processSingleFrame(
                    generator: generator,
                    time: time,
                    config: config,
                    trimmedCaption: trimmedCaption
                ) {
                    extractedFrames.append(frame)
                }
                onProgress(Double(idx + 1) / Double(sampleTimes.count) * 0.78)
            }

            guard !extractedFrames.isEmpty else {
                throw config.removeBackground ? GIFExportError.cutoutSubjectNotFound : GIFExportError.noFramesExtracted
            }

            var finalFrames = extractedFrames
            if extractedFrames.count > 2 {
                finalFrames.append(contentsOf: extractedFrames.dropFirst().dropLast().reversed())
            }

            let actualDelay = max(0.03, (clampedDuration / config.speed) / Double(extractedFrames.count))
            let outputURL = makeOutputURL(for: config.outputFormat)
            guard let destination = makeDestination(
                url: outputURL,
                format: config.outputFormat,
                frameCount: finalFrames.count
            ) else {
                throw GIFExportError.destinationCreationFailed
            }

            let frameProps = makeFrameProperties(format: config.outputFormat, delay: actualDelay)
            for (idx, frame) in finalFrames.enumerated() {
                try Task.checkCancellation()
                CGImageDestinationAddImage(destination, frame, frameProps as CFDictionary)
                onProgress(0.78 + Double(idx + 1) / Double(finalFrames.count) * 0.22)
            }

            guard CGImageDestinationFinalize(destination) else {
                try? FileManager.default.removeItem(at: outputURL)
                throw GIFExportError.finalizationFailed
            }

            let data = try Data(contentsOf: outputURL)
            return GIFExportResult(
                fileURL: outputURL,
                data: data,
                frameCount: finalFrames.count,
                fileSizeBytes: data.count,
                hasTransparency: config.removeBackground,
                outputFormat: config.outputFormat
            )
        } else {
            // Streaming path: write each frame immediately without retaining all CGImages in RAM.
            let outputURL = makeOutputURL(for: config.outputFormat)
            guard let destination = makeDestination(
                url: outputURL,
                format: config.outputFormat,
                frameCount: sampleTimes.count
            ) else {
                throw GIFExportError.destinationCreationFailed
            }

            let frameProps = makeFrameProperties(format: config.outputFormat, delay: estimatedDelay)
            var writtenCount = 0

            for (idx, time) in sampleTimes.enumerated() {
                try Task.checkCancellation()
                if let frame = processSingleFrame(
                    generator: generator,
                    time: time,
                    config: config,
                    trimmedCaption: trimmedCaption
                ) {
                    CGImageDestinationAddImage(destination, frame, frameProps as CFDictionary)
                    writtenCount += 1
                }
                onProgress(Double(idx + 1) / Double(sampleTimes.count) * 0.96)
            }

            guard writtenCount > 0 else {
                try? FileManager.default.removeItem(at: outputURL)
                throw config.removeBackground ? GIFExportError.cutoutSubjectNotFound : GIFExportError.noFramesExtracted
            }

            guard CGImageDestinationFinalize(destination) else {
                try? FileManager.default.removeItem(at: outputURL)
                throw GIFExportError.finalizationFailed
            }

            let data = try Data(contentsOf: outputURL)
            return GIFExportResult(
                fileURL: outputURL,
                data: data,
                frameCount: writtenCount,
                fileSizeBytes: data.count,
                hasTransparency: config.removeBackground,
                outputFormat: config.outputFormat
            )
        }
    }

    private static func processSingleFrame(
        generator: AVAssetImageGenerator,
        time: CMTime,
        config: GIFExportConfig,
        trimmedCaption: String
    ) -> CGImage? {
        guard let rawCG = try? generator.copyCGImage(at: time, actualTime: nil) else {
            return nil
        }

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

        guard let frameCG = processedCG else { return nil }

        if !trimmedCaption.isEmpty,
           let annotated = renderCaption(
            trimmedCaption,
            atTop: config.captionAtTop,
            preserveAlpha: config.removeBackground,
            onto: frameCG
           ) {
            return annotated
        }
        return frameCG
    }

    private static func makeOutputURL(for format: AnimatedOutputFormat) -> URL {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_anim_\(UUID().uuidString).\(format.fileExtension)")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }
        return outputURL
    }

    private static func makeDestination(
        url: URL,
        format: AnimatedOutputFormat,
        frameCount: Int
    ) -> CGImageDestination? {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            format.utType.identifier as CFString,
            frameCount,
            nil
        ) else {
            return nil
        }

        let fileProperties: [CFString: Any]
        switch format {
        case .gif:
            fileProperties = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFLoopCount: 0
                ]
            ]
        case .apng:
            fileProperties = [
                kCGImagePropertyPNGDictionary: [
                    kCGImagePropertyAPNGLoopCount: 0
                ]
            ]
        }
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        return destination
    }

    private static func makeFrameProperties(format: AnimatedOutputFormat, delay: Double) -> [CFString: Any] {
        switch format {
        case .gif:
            return [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                    kCGImagePropertyGIFUnclampedDelayTime: delay
                ]
            ]
        case .apng:
            return [
                kCGImagePropertyPNGDictionary: [
                    kCGImagePropertyAPNGDelayTime: delay,
                    kCGImagePropertyAPNGUnclampedDelayTime: delay
                ]
            ]
        }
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
