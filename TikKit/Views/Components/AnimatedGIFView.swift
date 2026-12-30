import CryptoKit
import ImageIO
import SwiftUI
import UIKit

struct AnimatedGIFView: UIViewRepresentable {
    let gifData: Data
    var maxPixelSize: CGFloat = 720

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIImageView {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.backgroundColor = .clear
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return imageView
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        let signature = Data(SHA256.hash(data: gifData))
        guard context.coordinator.lastSignature != signature else { return }

        context.coordinator.lastSignature = signature
        context.coordinator.decodeTask?.cancel()

        let dataCopy = gifData
        let targetMax = maxPixelSize
        context.coordinator.decodeTask = Task.detached(priority: .userInitiated) {
            let decoded = Self.decodeAnimatedImage(from: dataCopy, maxPixelSize: targetMax)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if context.coordinator.lastSignature == signature {
                    uiView.image = decoded
                }
            }
        }
    }

    static func dismantleUIView(_ uiView: UIImageView, coordinator: Coordinator) {
        coordinator.decodeTask?.cancel()
        coordinator.decodeTask = nil
        uiView.image = nil
    }

    final class Coordinator {
        var lastSignature: Data?
        var decodeTask: Task<Void, Never>?
    }

    private static func decodeAnimatedImage(from data: Data, maxPixelSize: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            return UIImage(data: data)
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(120, Int(maxPixelSize))
        ]

        var images: [UIImage] = []
        var totalDuration: Double = 0
        images.reserveCapacity(count)

        for index in 0..<count {
            if Task.isCancelled { return nil }
            let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, thumbOptions as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, index, nil)
            guard let cgImage else { continue }
            images.append(UIImage(cgImage: cgImage))
            totalDuration += frameDuration(at: index, source: source)
        }

        guard !images.isEmpty else { return nil }
        return UIImage.animatedImage(with: images, duration: max(0.2, totalDuration))
    }

    private static func frameDuration(at index: Int, source: CGImageSource) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.08
        }

        if let gifDict = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let unclamped = gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.01 {
                return unclamped
            }
            if let clamped = gifDict[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0.01 {
                return clamped
            }
        }

        if let pngDict = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            if let unclamped = pngDict[kCGImagePropertyAPNGUnclampedDelayTime] as? Double, unclamped > 0.01 {
                return unclamped
            }
            if let clamped = pngDict[kCGImagePropertyAPNGDelayTime] as? Double, clamped > 0.01 {
                return clamped
            }
        }

        return 0.08
    }
}

struct CheckerboardBackground: View {
    var squareSize: CGFloat = 12

    var body: some View {
        Canvas { context, size in
            let light = Color(white: 0.90)
            let dark = Color(white: 0.78)
            let cols = Int(ceil(size.width / squareSize))
            let rows = Int(ceil(size.height / squareSize))

            for row in 0..<rows {
                for col in 0..<cols {
                    let rect = CGRect(
                        x: CGFloat(col) * squareSize,
                        y: CGFloat(row) * squareSize,
                        width: squareSize,
                        height: squareSize
                    )
                    let isLight = (row + col).isMultiple(of: 2)
                    context.fill(Path(rect), with: .color(isLight ? light : dark))
                }
            }
        }
    }
}
