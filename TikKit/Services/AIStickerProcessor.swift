import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import UIKit
import Vision

enum StickerBorderColor: String, CaseIterable, Identifiable {
    case white = "Trắng"
    case black = "Đen"
    case yellow = "Vàng"
    case pink = "Hồng"
    case cyan = "Xanh ngọc"

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .white: return .white
        case .black: return .black
        case .yellow: return UIColor(red: 1.0, green: 0.85, blue: 0.15, alpha: 1.0)
        case .pink: return UIColor(red: 0.996, green: 0.173, blue: 0.333, alpha: 1.0)
        case .cyan: return UIColor(red: 0.145, green: 0.957, blue: 0.933, alpha: 1.0)
        }
    }
}

enum MediaCropPreset: String, CaseIterable, Identifiable {
    case original = "Gốc"
    case square = "1:1"
    case fourThree = "4:3"
    case portrait = "3:4"
    case widescreen = "16:9"
    case story = "9:16"

    var id: String { rawValue }

    var targetAspectRatio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1.0
        case .fourThree: return 4.0 / 3.0
        case .portrait: return 3.0 / 4.0
        case .widescreen: return 16.0 / 9.0
        case .story: return 9.0 / 16.0
        }
    }

    /// Returns a centered crop rectangle in pixel coordinates for the given image size.
    func cropRect(for size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0, let ratio = targetAspectRatio else {
            return CGRect(origin: .zero, size: size)
        }
        let currentRatio = size.width / size.height
        if abs(currentRatio - ratio) < 0.005 {
            return CGRect(origin: .zero, size: size)
        }

        if currentRatio > ratio {
            let newWidth = (size.height * ratio).rounded()
            let originX = ((size.width - newWidth) / 2.0).rounded()
            return CGRect(x: originX, y: 0, width: newWidth, height: size.height)
        } else {
            let newHeight = (size.width / ratio).rounded()
            let originY = ((size.height - newHeight) / 2.0).rounded()
            return CGRect(x: 0, y: originY, width: size.width, height: newHeight)
        }
    }

    func apply(to cgImage: CGImage) -> CGImage {
        guard self != .original else { return cgImage }
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let rect = cropRect(for: size)
        return cgImage.cropping(to: rect) ?? cgImage
    }
}

enum MemeCaptionBackground: String, CaseIterable, Identifiable {
    case none = "Không"
    case darkPill = "Nền tối"
    case lightPill = "Nền sáng"

    var id: String { rawValue }

    var uiColor: UIColor? {
        switch self {
        case .none: return nil
        case .darkPill: return UIColor.black.withAlphaComponent(0.72)
        case .lightPill: return UIColor.white.withAlphaComponent(0.84)
        }
    }
}

struct MemeCaptionStyle: Equatable {
    var text: String = ""
    var topText: String = ""
    var color: StickerBorderColor = .white
    var fontSizeScale: CGFloat = 1.0
    /// Normalized vertical center position in 0.08...0.92 (top = 0.12, center = 0.50, bottom = 0.88).
    var verticalPosition: CGFloat = 0.88
    var hasOutline: Bool = true
    var uppercase: Bool = false
    var backgroundStyle: MemeCaptionBackground = .none

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedTopText: String {
        topText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayText: String {
        let base = trimmedText
        return uppercase ? base.uppercased() : base
    }

    var displayTopText: String {
        let base = trimmedTopText
        return uppercase ? base.uppercased() : base
    }

    var hasAnyText: Bool {
        !trimmedText.isEmpty || !trimmedTopText.isEmpty
    }

    var strokeUIColor: UIColor {
        color == .black ? .white : .black
    }
}

enum MemeCaptionRenderer {
    static func drawCaption(_ style: MemeCaptionStyle, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }

        let top = style.displayTopText
        if !top.isEmpty {
            drawTextBlock(top, style: style, yRatio: 0.11, in: size)
        }

        let main = style.displayText
        if !main.isEmpty {
            drawTextBlock(main, style: style, yRatio: style.verticalPosition, in: size)
        }
    }

    private static func drawTextBlock(
        _ text: String,
        style: MemeCaptionStyle,
        yRatio: CGFloat,
        in size: CGSize
    ) {
        let baseFont = max(18, min(size.width, size.height) * 0.095)
        let fontSize = baseFont * max(0.7, min(1.5, style.fontSizeScale))

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        var attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
            .foregroundColor: style.color.uiColor,
            .paragraphStyle: paragraph
        ]
        if style.hasOutline {
            attributes[.strokeColor] = style.strokeUIColor
            attributes[.strokeWidth] = -5.5
        }

        let horizontalPadding = size.width * 0.055
        let maxWidth = max(40, size.width - horizontalPadding * 2)
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let textBounds = attributed.boundingRect(
            with: CGSize(width: maxWidth, height: size.height * 0.45),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )

        let clampedYRatio = max(0.08, min(0.92, yRatio))
        let drawHeight = ceil(textBounds.height) + 6
        let desiredCenterY = size.height * clampedYRatio
        let yPos = max(8, min(size.height - drawHeight - 8, desiredCenterY - drawHeight / 2.0))

        let drawRect = CGRect(
            x: horizontalPadding,
            y: yPos,
            width: maxWidth,
            height: drawHeight
        )

        if let pillColor = style.backgroundStyle.uiColor {
            let pillWidth = min(maxWidth + 18, ceil(textBounds.width) + 24)
            let pillRect = CGRect(
                x: (size.width - pillWidth) / 2.0,
                y: max(4, yPos - 4),
                width: pillWidth,
                height: drawHeight + 6
            )
            pillColor.setFill()
            UIBezierPath(roundedRect: pillRect, cornerRadius: max(10, fontSize * 0.35)).fill()
        }

        attributed.draw(in: drawRect)
    }

    static func renderCaption(_ style: MemeCaptionStyle, onto cgImage: CGImage, preserveAlpha: Bool) -> CGImage? {
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = !preserveAlpha

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let uiImage = renderer.image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: size))
            drawCaption(style, in: size)
        }
        return uiImage.cgImage
    }
}

struct DetectedSubjectInstance: Identifiable, Equatable {
    let id: Int
    /// Normalized bounding box in top-left image coordinate space (0...1).
    let normalizedBounds: CGRect
}

struct SubjectDetectionResult: Equatable {
    let instances: [DetectedSubjectInstance]
    let maskWidth: Int
    let maskHeight: Int
    let labelMap: [UInt8]

    /// Maps a normalized tap point (top-left coordinates 0...1) to a detected instance ID.
    func instanceID(atNormalizedPoint point: CGPoint) -> Int? {
        guard maskWidth > 0, maskHeight > 0,
              point.x >= 0, point.x <= 1,
              point.y >= 0, point.y <= 1 else {
            return nil
        }
        let px = min(maskWidth - 1, max(0, Int(point.x * CGFloat(maskWidth))))
        let py = min(maskHeight - 1, max(0, Int(point.y * CGFloat(maskHeight))))
        let idx = py * maskWidth + px
        guard idx >= 0, idx < labelMap.count else { return nil }
        let label = Int(labelMap[idx])
        if label > 0, instances.contains(where: { $0.id == label }) {
            return label
        }

        // Fallback: hit-test bounding box if user tapped slightly near subject edge.
        return instances
            .filter { $0.normalizedBounds.insetBy(dx: -0.02, dy: -0.02).contains(point) }
            .sorted { ($0.normalizedBounds.width * $0.normalizedBounds.height) < ($1.normalizedBounds.width * $1.normalizedBounds.height) }
            .first?
            .id
    }
}

struct StickerStyleConfig: Equatable {
    var removeBackground: Bool = true
    var borderWidth: CGFloat = 10
    var borderColor: StickerBorderColor = .white
    var addShadow: Bool = true
    var transform: MediaTransform = .identity
    var colorFilter: MediaColorFilter = .none
    var tiltDegrees: Double = 0
    var cropPreset: MediaCropPreset = .original
    /// Empty means keep all detected foreground instances.
    var selectedInstanceIDs: Set<Int> = []
    var caption: MemeCaptionStyle = MemeCaptionStyle()
    var canvasSize: CGFloat = 512
}

struct GeneratedStickerResult {
    let image: UIImage
    let pngData: Data
    let fileURL: URL
}

struct CapturedFrameResult {
    let image: UIImage
    let pngData: Data
    let fileURL: URL
}

enum StickerProcessorError: LocalizedError {
    case frameExtractionFailed
    case subjectNotFound
    case renderingFailed

    var errorDescription: String? {
        switch self {
        case .frameExtractionFailed:
            return "Không thể lấy khung hình tại thời điểm này."
        case .subjectNotFound:
            return "AI không nhận diện được chủ thể rõ ràng trong khung hình này. Hãy thử khung hình khác hoặc tắt tách nền."
        case .renderingFailed:
            return "Không thể tạo ảnh Sticker PNG."
        }
    }
}

enum AIStickerProcessor {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Extracts an exact upright frame from the video at the given timestamp.
    static func extractFrame(from videoURL: URL, at seconds: Double) async throws -> UIImage {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 1280, height: 1280)

        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        do {
            let cgImage = try await generator.image(at: time).image
            return UIImage(cgImage: cgImage)
        } catch {
            throw StickerProcessorError.frameExtractionFailed
        }
    }

    /// Extracts a full-resolution original PNG frame without downscaling, applying optional transform & filter.
    static func extractHDFrame(
        from videoURL: URL,
        at seconds: Double,
        transform: MediaTransform = .identity,
        colorFilter: MediaColorFilter = .none
    ) async throws -> CapturedFrameResult {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = .zero

        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let rawCG: CGImage
        do {
            rawCG = try await generator.image(at: time).image
        } catch {
            throw StickerProcessorError.frameExtractionFailed
        }

        let transformedCG = transform.apply(to: rawCG)
        let filteredCG = colorFilter.apply(to: transformedCG, context: ciContext)
        let image = UIImage(cgImage: filteredCG)
        guard let pngData = image.pngData() else {
            throw StickerProcessorError.renderingFailed
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_hdframe_\(UUID().uuidString).png")
        try pngData.write(to: outputURL, options: .atomic)
        return CapturedFrameResult(image: image, pngData: pngData, fileURL: outputURL)
    }

    /// Detects individual foreground instances in the image so users can tap to pick/exclude subjects.
    static func detectSubjects(
        in sourceImage: UIImage,
        transform: MediaTransform = .identity,
        cropPreset: MediaCropPreset = .original
    ) async throws -> SubjectDetectionResult {
        try await Task.detached(priority: .userInitiated) {
            let upright = normalizeOrientation(sourceImage)
            guard let rawCG = upright.cgImage else {
                return SubjectDetectionResult(instances: [], maskWidth: 0, maskHeight: 0, labelMap: [])
            }
            let transformedCG = transform.apply(to: rawCG)
            let croppedCG = cropPreset.apply(to: transformedCG)
            let inputCI = CIImage(cgImage: croppedCG)
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(ciImage: inputCI, options: [:])
            try handler.perform([request])

            guard let observation = request.results?.first,
                  !observation.allInstances.isEmpty else {
                return SubjectDetectionResult(instances: [], maskWidth: 0, maskHeight: 0, labelMap: [])
            }

            let maskBuffer = observation.instanceMask
            CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }

            let width = CVPixelBufferGetWidth(maskBuffer)
            let height = CVPixelBufferGetHeight(maskBuffer)
            let bytesPerRow = CVPixelBufferGetBytesPerRow(maskBuffer)
            guard width > 0, height > 0, let baseAddress = CVPixelBufferGetBaseAddress(maskBuffer) else {
                return SubjectDetectionResult(instances: [], maskWidth: 0, maskHeight: 0, labelMap: [])
            }

            let srcPtr = baseAddress.assumingMemoryBound(to: UInt8.self)
            var labelMap = [UInt8](repeating: 0, count: width * height)

            var minXs: [Int: Int] = [:]
            var maxXs: [Int: Int] = [:]
            var minYs: [Int: Int] = [:]
            var maxYs: [Int: Int] = [:]

            let validIDs = Set(observation.allInstances)

            for y in 0..<height {
                let rowStart = y * bytesPerRow
                let dstRowStart = y * width
                for x in 0..<width {
                    let val = srcPtr[rowStart + x]
                    labelMap[dstRowStart + x] = val
                    if val > 0 {
                        let id = Int(val)
                        guard validIDs.contains(id) else { continue }
                        minXs[id] = min(minXs[id] ?? x, x)
                        maxXs[id] = max(maxXs[id] ?? x, x)
                        minYs[id] = min(minYs[id] ?? y, y)
                        maxYs[id] = max(maxYs[id] ?? y, y)
                    }
                }
            }

            let instances: [DetectedSubjectInstance] = observation.allInstances.compactMap { id in
                guard let minX = minXs[id],
                      let maxX = maxXs[id],
                      let minY = minYs[id],
                      let maxY = maxYs[id] else {
                    return nil
                }
                let rect = CGRect(
                    x: CGFloat(minX) / CGFloat(width),
                    y: CGFloat(minY) / CGFloat(height),
                    width: CGFloat(maxX - minX + 1) / CGFloat(width),
                    height: CGFloat(maxY - minY + 1) / CGFloat(height)
                )
                return DetectedSubjectInstance(id: id, normalizedBounds: rect)
            }.sorted { $0.id < $1.id }

            return SubjectDetectionResult(
                instances: instances,
                maskWidth: width,
                maskHeight: height,
                labelMap: labelMap
            )
        }.value
    }

    /// Removes background from a single GIF/APNG frame while keeping exact canvas extent so animated frames never jump.
    static func cutoutFrameForGIF(
        _ sourceCG: CGImage,
        borderWidth: CGFloat,
        borderColor: StickerBorderColor
    ) throws -> CGImage {
        let inputCI = CIImage(cgImage: sourceCG)
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: inputCI, options: [:])
        try handler.perform([request])

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty else {
            throw StickerProcessorError.subjectNotFound
        }

        let maskBuffer = try observation.generateScaledMaskForImage(
            forInstances: observation.allInstances,
            from: handler
        )
        let maskCI = CIImage(cvPixelBuffer: maskBuffer)

        let blendFilter = CIFilter.blendWithMask()
        blendFilter.inputImage = inputCI
        blendFilter.backgroundImage = CIImage.empty()
        blendFilter.maskImage = maskCI

        guard let cutoutCI = blendFilter.outputImage else {
            throw StickerProcessorError.renderingFailed
        }

        let extent = inputCI.extent
        var compositedCI = cutoutCI

        if borderWidth > 0.5 {
            let maxSide = max(extent.width, extent.height)
            let scaledBorder = (borderWidth / 480.0) * maxSide
            let blackMargin = CIImage(color: .black).cropped(to: extent)
            let paddedMask = maskCI.composited(over: blackMargin).cropped(to: extent)
            let morphFilter = CIFilter.morphologyMaximum()
            morphFilter.inputImage = paddedMask
            morphFilter.radius = Float(scaledBorder)

            if let dilatedMask = morphFilter.outputImage?.cropped(to: extent) {
                let borderColorImage = CIImage(color: CIColor(color: borderColor.uiColor))
                    .cropped(to: extent)
                let borderBlend = CIFilter.blendWithMask()
                borderBlend.inputImage = borderColorImage
                borderBlend.backgroundImage = CIImage.empty()
                borderBlend.maskImage = dilatedMask

                if let borderCI = borderBlend.outputImage {
                    compositedCI = cutoutCI.composited(over: borderCI)
                }
            }
        }

        guard let renderedCG = ciContext.createCGImage(compositedCI, from: extent) else {
            throw StickerProcessorError.renderingFailed
        }
        return renderedCG
    }

    /// Generates a 512x512 transparent PNG sticker using Apple's on-device Vision foreground instance mask (iOS 17+).
    static func generateSticker(
        from sourceImage: UIImage,
        style: StickerStyleConfig
    ) async throws -> GeneratedStickerResult {
        try await Task.detached(priority: .userInitiated) {
            let uprightImage = normalizeOrientation(sourceImage)
            guard let rawCG = uprightImage.cgImage else {
                throw StickerProcessorError.renderingFailed
            }
            let transformedCG = style.transform.apply(to: rawCG)
            let croppedCG = style.cropPreset.apply(to: transformedCG)
            let filteredCG = style.colorFilter.apply(to: croppedCG, context: ciContext)
            let preparedImage = UIImage(cgImage: filteredCG)

            let processedImage: UIImage
            if style.removeBackground {
                processedImage = try performOnDeviceCutout(sourceCG: filteredCG, style: style)
            } else {
                processedImage = renderRoundedCardSticker(sourceImage: preparedImage, style: style)
            }

            let finalSticker = composeFinalCanvas(
                stickerImage: processedImage,
                caption: style.caption,
                tiltDegrees: style.tiltDegrees,
                canvasSize: style.canvasSize
            )

            guard let pngData = finalSticker.pngData() else {
                throw StickerProcessorError.renderingFailed
            }

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("tikkit_sticker_\(UUID().uuidString).png")
            try pngData.write(to: outputURL, options: .atomic)

            return GeneratedStickerResult(image: finalSticker, pngData: pngData, fileURL: outputURL)
        }.value
    }

    private static func performOnDeviceCutout(
        sourceCG: CGImage,
        style: StickerStyleConfig
    ) throws -> UIImage {
        let inputCI = CIImage(cgImage: sourceCG)
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: inputCI, options: [:])
        try handler.perform([request])

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty else {
            throw StickerProcessorError.subjectNotFound
        }

        let targetInstances: IndexSet
        if style.selectedInstanceIDs.isEmpty {
            targetInstances = observation.allInstances
        } else {
            let intersected = observation.allInstances.intersection(IndexSet(style.selectedInstanceIDs))
            targetInstances = intersected.isEmpty ? observation.allInstances : intersected
        }

        let maskBuffer = try observation.generateScaledMaskForImage(
            forInstances: targetInstances,
            from: handler
        )
        let maskCI = CIImage(cvPixelBuffer: maskBuffer)

        let blendFilter = CIFilter.blendWithMask()
        blendFilter.inputImage = inputCI
        blendFilter.backgroundImage = CIImage.empty()
        blendFilter.maskImage = maskCI

        guard let cutoutCI = blendFilter.outputImage else {
            throw StickerProcessorError.renderingFailed
        }

        let maxSide = max(inputCI.extent.width, inputCI.extent.height)
        let scaledBorder = (style.borderWidth / 512.0) * maxSide
        let pad = ceil(scaledBorder + (style.addShadow ? maxSide * 0.035 : 4))
        let paddedExtent = inputCI.extent.insetBy(dx: -pad, dy: -pad)

        var compositedCI = cutoutCI

        if scaledBorder > 0.5 {
            let blackMargin = CIImage(color: .black).cropped(to: paddedExtent)
            let paddedMask = maskCI.composited(over: blackMargin).cropped(to: paddedExtent)
            let morphFilter = CIFilter.morphologyMaximum()
            morphFilter.inputImage = paddedMask
            morphFilter.radius = Float(scaledBorder)

            if let dilatedMask = morphFilter.outputImage?.cropped(to: paddedExtent) {
                let borderColorImage = CIImage(color: CIColor(color: style.borderColor.uiColor))
                    .cropped(to: paddedExtent)

                let borderBlend = CIFilter.blendWithMask()
                borderBlend.inputImage = borderColorImage
                borderBlend.backgroundImage = CIImage.empty()
                borderBlend.maskImage = dilatedMask

                if let borderCI = borderBlend.outputImage {
                    compositedCI = cutoutCI.composited(over: borderCI)

                    if style.addShadow {
                        let shadowColor = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.32))
                            .cropped(to: paddedExtent)
                        let shadowBlend = CIFilter.blendWithMask()
                        shadowBlend.inputImage = shadowColor
                        shadowBlend.backgroundImage = CIImage.empty()
                        shadowBlend.maskImage = dilatedMask

                        if let rawShadow = shadowBlend.outputImage {
                            let blur = CIFilter.gaussianBlur()
                            blur.inputImage = rawShadow
                            blur.radius = Float(max(4, maxSide * 0.015))
                            if let blurredShadow = blur.outputImage?
                                .transformed(by: CGAffineTransform(translationX: 0, y: -maxSide * 0.01))
                                .cropped(to: paddedExtent) {
                                compositedCI = compositedCI.composited(over: blurredShadow)
                            }
                        }
                    }
                }
            }
        }

        guard let renderedCG = ciContext.createCGImage(compositedCI, from: paddedExtent) else {
            throw StickerProcessorError.renderingFailed
        }

        if let croppedCG = cropToOpaqueBounds(renderedCG, padding: 8) {
            return UIImage(cgImage: croppedCG)
        }
        return UIImage(cgImage: renderedCG)
    }

    private static func renderRoundedCardSticker(
        sourceImage: UIImage,
        style: StickerStyleConfig
    ) -> UIImage {
        let size = sourceImage.size
        let side = min(size.width, size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let canvas = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        return renderer.image { ctx in
            let border = (style.borderWidth / 512.0) * side
            let insetRect = CGRect(origin: .zero, size: canvas).insetBy(dx: border, dy: border)
            let cornerRadius = side * 0.14
            let clipPath = UIBezierPath(roundedRect: insetRect, cornerRadius: cornerRadius)

            if border > 0 {
                style.borderColor.uiColor.setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: canvas), cornerRadius: cornerRadius + border).fill()
            }

            ctx.cgContext.saveGState()
            clipPath.addClip()
            let drawRect = aspectFillRect(for: size, in: insetRect)
            sourceImage.draw(in: drawRect)
            ctx.cgContext.restoreGState()
        }
    }

    private static func composeFinalCanvas(
        stickerImage: UIImage,
        caption: MemeCaptionStyle,
        tiltDegrees: Double,
        canvasSize: CGFloat
    ) -> UIImage {
        let targetSize = CGSize(width: canvasSize, height: canvasSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            let margin: CGFloat = 18
            let availableRect = CGRect(
                x: margin,
                y: margin,
                width: canvasSize - margin * 2,
                height: canvasSize - margin * 2
            )

            let clampedTilt = max(-45.0, min(45.0, tiltDegrees))
            if abs(clampedTilt) > 0.2,
               stickerImage.size.width > 0,
               stickerImage.size.height > 0 {
                let rad = CGFloat(clampedTilt) * .pi / 180.0
                let absCos = abs(cos(rad))
                let absSin = abs(sin(rad))
                let srcW = stickerImage.size.width
                let srcH = stickerImage.size.height
                let rotatedBoundW = srcW * absCos + srcH * absSin
                let rotatedBoundH = srcW * absSin + srcH * absCos
                let scale = min(availableRect.width / rotatedBoundW, availableRect.height / rotatedBoundH)
                let drawW = srcW * scale
                let drawH = srcH * scale

                ctx.cgContext.saveGState()
                ctx.cgContext.interpolationQuality = .high
                ctx.cgContext.translateBy(x: availableRect.midX, y: availableRect.midY)
                ctx.cgContext.rotate(by: rad)
                stickerImage.draw(in: CGRect(x: -drawW / 2.0, y: -drawH / 2.0, width: drawW, height: drawH))
                ctx.cgContext.restoreGState()
            } else {
                let fitRect = aspectFitRect(for: stickerImage.size, in: availableRect)
                stickerImage.draw(in: fitRect)
            }

            MemeCaptionRenderer.drawCaption(caption, in: targetSize)
        }
    }

    static func normalizeOrientation(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil {
            return image
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static func cropToOpaqueBounds(_ cgImage: CGImage, padding: Int) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var rawData = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &rawData,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0
        let alphaThreshold: UInt8 = 12

        let step = width > 600 ? 2 : 1
        var y = 0
        while y < height {
            let rowOffset = y * bytesPerRow
            var x = 0
            while x < width {
                let alpha = rawData[rowOffset + x * bytesPerPixel + 3]
                if alpha > alphaThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
                x += step
            }
            y += step
        }

        guard minX < maxX, minY < maxY else { return nil }

        let cropX = max(0, minX - padding)
        let cropY = max(0, minY - padding)
        let cropMaxX = min(width, maxX + padding + step)
        let cropMaxY = min(height, maxY + padding + step)

        let cropRect = CGRect(
            x: cropX,
            y: cropY,
            width: cropMaxX - cropX,
            height: cropMaxY - cropY
        )
        return cgImage.cropping(to: cropRect)
    }

    static func aspectFitRect(for source: CGSize, in bounds: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return bounds }
        let scale = min(bounds.width / source.width, bounds.height / source.height)
        let w = source.width * scale
        let h = source.height * scale
        return CGRect(
            x: bounds.midX - w / 2,
            y: bounds.midY - h / 2,
            width: w,
            height: h
        )
    }

    static func aspectFillRect(for source: CGSize, in bounds: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return bounds }
        let scale = max(bounds.width / source.width, bounds.height / source.height)
        let w = source.width * scale
        let h = source.height * scale
        return CGRect(
            x: bounds.midX - w / 2,
            y: bounds.midY - h / 2,
            width: w,
            height: h
        )
    }
}
