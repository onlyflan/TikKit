import Foundation
import ImageIO
import UIKit

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 120
        cache.totalCostLimit = 40 * 1024 * 1024
    }

    func thumbnail(for url: URL, maxPixelSize: CGFloat = 320) async -> UIImage? {
        let key = cacheKey(for: url, maxPixelSize: maxPixelSize) as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let fileURL = url
        let targetMax = maxPixelSize
        let decoded = await Task.detached(priority: .utility) { () -> UIImage? in
            let options: [CFString: Any] = [
                kCGImageSourceShouldCache: false
            ]
            guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options as CFDictionary) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(64, Int(targetMax)),
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: cgImage)
        }.value

        if let decoded {
            let cost = Int(decoded.size.width * decoded.size.height * 4)
            cache.setObject(decoded, forKey: key, cost: max(1, cost))
        }
        return decoded
    }

    func invalidate(url: URL) {
        let sizes: [CGFloat] = [240, 320, 480, 720]
        for size in sizes {
            cache.removeObject(forKey: cacheKey(for: url, maxPixelSize: size) as NSString)
        }
    }

    func clearAll() {
        cache.removeAllObjects()
    }

    private func cacheKey(for url: URL, maxPixelSize: CGFloat) -> String {
        "\(url.path)#\(Int(maxPixelSize))"
    }
}
