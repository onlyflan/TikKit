import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

/// Clockwise 90-degree rotation increments shared across GIF Studio, Sticker AI, Slides, Vault, and Video Editor.
enum MediaRotation: Int, CaseIterable, Identifiable, Codable, Sendable {
    case deg0 = 0
    case deg90 = 90
    case deg180 = 180
    case deg270 = 270

    var id: Int { rawValue }

    var degrees: Int { rawValue }

    var radians: CGFloat {
        CGFloat(rawValue) * .pi / 180.0
    }

    var swapsDimensions: Bool {
        self == .deg90 || self == .deg270
    }

    var displayLabel: String {
        "\(rawValue)°"
    }

    func rotatedClockwise() -> MediaRotation {
        switch self {
        case .deg0: return .deg90
        case .deg90: return .deg180
        case .deg180: return .deg270
        case .deg270: return .deg0
        }
    }

    func rotatedCounterClockwise() -> MediaRotation {
        switch self {
        case .deg0: return .deg270
        case .deg90: return .deg0
        case .deg180: return .deg90
        case .deg270: return .deg180
        }
    }
}

/// Orthogonal rotation (0°/90°/180°/270° clockwise) followed by horizontal/vertical flip in post-rotation screen space.
struct MediaTransform: Equatable, Codable, Sendable {
    var rotation: MediaRotation = .deg0
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false

    static let identity = MediaTransform()

    var isIdentity: Bool {
        rotation == .deg0 && !flipHorizontal && !flipVertical
    }

    var summaryLabel: String? {
        guard !isIdentity else { return nil }
        var parts: [String] = []
        if rotation != .deg0 {
            parts.append(rotation.displayLabel)
        }
        if flipHorizontal {
            parts.append("Lật ngang")
        }
        if flipVertical {
            parts.append("Lật dọc")
        }
        return parts.joined(separator: " • ")
    }

    mutating func rotateLeft() {
        rotation = rotation.rotatedCounterClockwise()
    }

    mutating func rotateRight() {
        rotation = rotation.rotatedClockwise()
    }

    mutating func toggleFlipHorizontal() {
        flipHorizontal.toggle()
    }

    mutating func toggleFlipVertical() {
        flipVertical.toggle()
    }

    mutating func reset() {
        rotation = .deg0
        flipHorizontal = false
        flipVertical = false
    }

    func transformedSize(for size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return size }
        return rotation.swapsDimensions
            ? CGSize(width: size.height, height: size.width)
            : size
    }

    /// Applies rotation then flip to a CGImage while preserving transparency.
    func apply(to cgImage: CGImage) -> CGImage {
        guard !isIdentity else { return cgImage }

        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { return cgImage }

        let outSize = transformedSize(for: CGSize(width: srcW, height: srcH))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: outSize, format: format)
        let rendered = renderer.image { ctx in
            let cgCtx = ctx.cgContext
            cgCtx.interpolationQuality = .high
            cgCtx.translateBy(x: outSize.width / 2.0, y: outSize.height / 2.0)
            cgCtx.scaleBy(
                x: flipHorizontal ? -1.0 : 1.0,
                y: flipVertical ? -1.0 : 1.0
            )
            cgCtx.rotate(by: rotation.radians)
            UIImage(cgImage: cgImage).draw(
                in: CGRect(x: -srcW / 2.0, y: -srcH / 2.0, width: srcW, height: srcH)
            )
        }
        return rendered.cgImage ?? cgImage
    }

    /// Applies rotation then flip to an upright-normalized UIImage.
    func apply(to uiImage: UIImage) -> UIImage {
        let upright = AIStickerProcessor.normalizeOrientation(uiImage)
        guard !isIdentity, let cg = upright.cgImage else { return upright }
        return UIImage(cgImage: apply(to: cg))
    }

    /// Applies rotation then flip to a CIImage (Y-up coordinate space), placing output at origin (0, 0).
    func apply(to ciImage: CIImage) -> CIImage {
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return ciImage }

        let normalized = (extent.origin == .zero)
            ? ciImage
            : ciImage.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))

        guard !isIdentity else { return normalized }

        let normExtent = normalized.extent
        let outSize = transformedSize(for: normExtent.size)

        let centered = normalized.transformed(
            by: CGAffineTransform(translationX: -normExtent.midX, y: -normExtent.midY)
        )
        // CoreImage uses Y-up coordinates, so clockwise rotation is a negative angle.
        let rotated = centered.transformed(
            by: CGAffineTransform(rotationAngle: -rotation.radians)
        )
        let flipped = rotated.transformed(
            by: CGAffineTransform(
                scaleX: flipHorizontal ? -1.0 : 1.0,
                y: flipVertical ? -1.0 : 1.0
            )
        )
        return flipped.transformed(
            by: CGAffineTransform(translationX: outSize.width / 2.0, y: outSize.height / 2.0)
        )
    }
}

/// Pure CoreImage color & meme filters shared across GIF/APNG Studio, Sticker AI, and Video Editor.
enum MediaColorFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "Gốc"
    case vivid = "Sống động"
    case noir = "Trắng đen"
    case warm = "Ấm áp"
    case vintage = "Retro"
    case deepFried = "Meme Cháy"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .none: return "circle.slash"
        case .vivid: return "sparkles"
        case .noir: return "circle.lefthalf.filled"
        case .warm: return "sun.max.fill"
        case .vintage: return "camera.filters"
        case .deepFried: return "flame.fill"
        }
    }

    private static let sharedContext = CIContext(options: [.useSoftwareRenderer: false])

    func apply(to ciImage: CIImage) -> CIImage {
        guard self != .none else { return ciImage }
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return ciImage }

        let output: CIImage?
        switch self {
        case .none:
            return ciImage

        case .vivid:
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.saturation = 1.38
            controls.contrast = 1.12
            controls.brightness = 0.02
            output = controls.outputImage

        case .noir:
            let noir = CIFilter.photoEffectNoir()
            noir.inputImage = ciImage
            output = noir.outputImage

        case .warm:
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = ciImage
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: 4900, y: 12)
            if let warmed = temp.outputImage {
                let controls = CIFilter.colorControls()
                controls.inputImage = warmed
                controls.saturation = 1.14
                controls.contrast = 1.05
                output = controls.outputImage
            } else {
                output = nil
            }

        case .vintage:
            let instant = CIFilter.photoEffectInstant()
            instant.inputImage = ciImage
            if let toned = instant.outputImage {
                let vignette = CIFilter.vignette()
                vignette.inputImage = toned
                vignette.intensity = 0.85
                vignette.radius = Float(max(extent.width, extent.height) * 0.6)
                output = vignette.outputImage
            } else {
                output = nil
            }

        case .deepFried:
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.saturation = 2.45
            controls.contrast = 1.65
            controls.brightness = 0.04
            if let boosted = controls.outputImage {
                let sharpen = CIFilter.sharpenLuminance()
                sharpen.inputImage = boosted
                sharpen.sharpness = 1.8
                output = sharpen.outputImage
            } else {
                output = nil
            }
        }

        return (output ?? ciImage).cropped(to: extent)
    }

    func apply(to cgImage: CGImage, context: CIContext? = nil) -> CGImage {
        guard self != .none else { return cgImage }
        let inputCI = CIImage(cgImage: cgImage)
        let filteredCI = apply(to: inputCI)
        let ctx = context ?? Self.sharedContext
        return ctx.createCGImage(filteredCI, from: inputCI.extent) ?? cgImage
    }

    func apply(to uiImage: UIImage) -> UIImage {
        guard self != .none else { return uiImage }
        let upright = AIStickerProcessor.normalizeOrientation(uiImage)
        guard let cg = upright.cgImage else { return upright }
        return UIImage(cgImage: apply(to: cg))
    }
}
