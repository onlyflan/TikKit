import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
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

struct StickerStyleConfig: Equatable {
    var removeBackground: Bool = true
    var borderWidth: CGFloat = 10
    var borderColor: StickerBorderColor = .white
    var addShadow: Bool = true
    var captionText: String = ""
    var captionAtTop: Bool = false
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

    /// Extracts a full-resolution original PNG frame without downscaling.
    static func extractHDFrame(from videoURL: URL, at seconds: Double) async throws -> CapturedFrameResult {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = .zero

        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let cgImage: CGImage
        do {
            cgImage = try await generator.image(at: time).image
        } catch {
            throw StickerProcessorError.frameExtractionFailed
        }

        let image = UIImage(cgImage: cgImage)
        guard let pngData = image.pngData() else {
            throw StickerProcessorError.renderingFailed
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_hdframe_\(UUID().uuidString).png")
        try pngData.write(to: outputURL, options: .atomic)
        return CapturedFrameResult(image: image, pngData: pngData, fileURL: outputURL)
    }

    /// Removes background from a single GIF frame while keeping exact canvas extent so animated frames never jump.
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
            guard let sourceCG = uprightImage.cgImage else {
                throw StickerProcessorError.renderingFailed
            }

            let processedImage: UIImage
            if style.removeBackground {
                processedImage = try performOnDeviceCutout(sourceCG: sourceCG, style: style)
            } else {
                processedImage = renderRoundedCardSticker(sourceImage: uprightImage, style: style)
            }

            let finalSticker = composeFinalCanvas(
                stickerImage: processedImage,
                caption: style.captionText.trimmingCharacters(in: .whitespacesAndNewlines),
                captionAtTop: style.captionAtTop,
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

        // Expand canvas slightly so dilated outline and drop shadow aren't clipped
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

        // Tightly crop to non-transparent subject bounding box so sticker fills the 512x512 frame cleanly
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
        caption: String,
        captionAtTop: Bool,
        canvasSize: CGFloat
    ) -> UIImage {
        let targetSize = CGSize(width: canvasSize, height: canvasSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            let margin: CGFloat = 18
            let availableRect = CGRect(
                x: margin,
                y: margin,
                width: canvasSize - margin * 2,
                height: canvasSize - margin * 2
            )

            let fitRect = aspectFitRect(for: stickerImage.size, in: availableRect)
            stickerImage.draw(in: fitRect)

            guard !caption.isEmpty else { return }

            let fontSize = canvasSize * 0.115
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
                .foregroundColor: UIColor.white,
                .strokeColor: UIColor.black,
                .strokeWidth: -6.0,
                .paragraphStyle: paragraph
            ]

            let attributed = NSAttributedString(string: caption, attributes: attributes)
            let maxWidth = canvasSize - 32
            let textBounds = attributed.boundingRect(
                with: CGSize(width: maxWidth, height: canvasSize * 0.42),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )

            let yPos: CGFloat = captionAtTop
                ? 16
                : max(16, canvasSize - textBounds.height - 16)

            let textRect = CGRect(
                x: 16,
                y: yPos,
                width: maxWidth,
                height: ceil(textBounds.height) + 6
            )
            attributed.draw(in: textRect)
        }
    }

    private static func normalizeOrientation(_ image: UIImage) -> UIImage {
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

    /// Scans alpha channel in a fast RGBA bitmap to tightly crop transparent margins.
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

        // Stride by 2 pixels for speed, then pad safely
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

    private static func aspectFitRect(for source: CGSize, in bounds: CGRect) -> CGRect {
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

    private static func aspectFillRect(for source: CGSize, in bounds: CGRect) -> CGRect {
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
