import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum SlideshowExportError: LocalizedError {
    case noImages
    case writerSetupFailed
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noImages:
            return "Không có ảnh slide để ghép."
        case .writerSetupFailed:
            return "Không thể khởi tạo trình xuất video MP4."
        case .exportFailed(let msg):
            return "Xuất slideshow thất bại: \(msg)"
        }
    }
}

enum SlideshowExporter {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Downloads slide images and renders a 720x1280 H.264 MP4 slideshow with optional background music fade-out.
    static func exportSlideshowVideo(
        imageURLs: [URL],
        musicURL: URL?,
        secondsPerSlide: Double = 2.0,
        includeMusic: Bool = true,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard !imageURLs.isEmpty else {
            throw SlideshowExportError.noImages
        }

        let safeSeconds = max(0.8, min(6.0, secondsPerSlide))
        let canvasSize = CGSize(width: 720, height: 1280)

        // 1. Download all slide images (0...0.45)
        var images: [UIImage] = []
        images.reserveCapacity(imageURLs.count)

        for (index, url) in imageURLs.enumerated() {
            try Task.checkCancellation()
            let data = try await TikTokVideoResolver.downloadImageData(from: url)
            if let image = UIImage(data: data) {
                images.append(AIStickerProcessor.normalizeOrientation(image))
            }
            onProgress(Double(index + 1) / Double(imageURLs.count) * 0.45)
        }

        guard !images.isEmpty else {
            throw SlideshowExportError.noImages
        }

        // 2. Write silent H.264 MP4 video using AVAssetWriter (0.45...0.85)
        let silentURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_slideshow_raw_\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: silentURL)

        let totalDuration = Double(images.count) * safeSeconds

        try await Task.detached(priority: .userInitiated) {
            try writeVideo(
                images: images,
                secondsPerSlide: safeSeconds,
                canvasSize: canvasSize,
                outputURL: silentURL
            ) { writeProgress in
                onProgress(0.45 + writeProgress * 0.40)
            }
        }.value

        // 3. Optionally mux background music with 1.0s fade-out (0.85...1.0)
        guard includeMusic, let musicURL else {
            onProgress(1.0)
            return silentURL
        }

        try Task.checkCancellation()
        onProgress(0.87)

        do {
            let downloadedAudio = try await TikTokVideoResolver.downloadAudio(
                from: musicURL,
                fileName: "tikkit_slideshow_audio_\(UUID().uuidString).mp3"
            )
            defer { try? FileManager.default.removeItem(at: downloadedAudio) }

            let finalURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("tikkit_slideshow_\(UUID().uuidString).mp4")
            try? FileManager.default.removeItem(at: finalURL)

            try await muxAudio(
                videoURL: silentURL,
                audioURL: downloadedAudio,
                videoDuration: totalDuration,
                outputURL: finalURL
            )
            try? FileManager.default.removeItem(at: silentURL)
            onProgress(1.0)
            return finalURL
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: silentURL)
            throw CancellationError()
        } catch {
            // Fall back to silent video if music track cannot be downloaded/muxed.
            onProgress(1.0)
            return silentURL
        }
    }

    /// Downloads slide images and encodes a looping animated GIF (max 480px).
    static func exportSlideshowGIF(
        imageURLs: [URL],
        secondsPerSlide: Double = 1.5,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> GIFExportResult {
        guard !imageURLs.isEmpty else {
            throw SlideshowExportError.noImages
        }
        let safeDelay = max(0.3, min(5.0, secondsPerSlide))
        let maxSide: CGFloat = 480

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_slideshow_\(UUID().uuidString).gif")
        try? FileManager.default.removeItem(at: outputURL)

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            imageURLs.count,
            nil
        ) else {
            throw GIFExportError.destinationCreationFailed
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: safeDelay,
                kCGImagePropertyGIFUnclampedDelayTime: safeDelay
            ]
        ]

        var writtenCount = 0
        for (index, url) in imageURLs.enumerated() {
            try Task.checkCancellation()
            let data = try await TikTokVideoResolver.downloadImageData(from: url)
            if let img = UIImage(data: data) {
                let upright = AIStickerProcessor.normalizeOrientation(img)
                if let frameCG = renderSlideImage(upright, maxDimension: maxSide) {
                    CGImageDestinationAddImage(destination, frameCG, frameProps as CFDictionary)
                    writtenCount += 1
                }
            }
            onProgress(Double(index + 1) / Double(imageURLs.count) * 0.94)
        }

        guard writtenCount > 0 else {
            try? FileManager.default.removeItem(at: outputURL)
            throw SlideshowExportError.noImages
        }
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw GIFExportError.finalizationFailed
        }

        let data = try Data(contentsOf: outputURL)
        onProgress(1.0)
        return GIFExportResult(
            fileURL: outputURL,
            data: data,
            frameCount: writtenCount,
            fileSizeBytes: data.count,
            hasTransparency: false,
            outputFormat: .gif
        )
    }

    private static func writeVideo(
        images: [UIImage],
        secondsPerSlide: Double,
        canvasSize: CGSize,
        outputURL: URL,
        onProgress: (Double) -> Void
    ) throws {
        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
            throw SlideshowExportError.writerSetupFailed
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(canvasSize.width),
            AVVideoHeightKey: Int(canvasSize.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 3_500_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(canvasSize.width),
            kCVPixelBufferHeightKey as String: Int(canvasSize.height)
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: pixelAttributes
        )

        guard writer.canAdd(input) else {
            throw SlideshowExportError.writerSetupFailed
        }
        writer.add(input)

        guard writer.startWriting() else {
            throw SlideshowExportError.exportFailed(writer.error?.localizedDescription ?? "Không thể bắt đầu ghi video.")
        }
        writer.startSession(atSourceTime: .zero)

        let timescale: CMTimeScale = 600
        let slideDurationTicks = Int64((secondsPerSlide * Double(timescale)).rounded())

        for (index, image) in images.enumerated() {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                if Task.isCancelled {
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outputURL)
                    throw CancellationError()
                }
                Thread.sleep(forTimeInterval: 0.01)
            }

            guard let buffer = makePixelBuffer(from: image, canvasSize: canvasSize, pool: adaptor.pixelBufferPool) else {
                continue
            }
            let presentationTime = CMTime(value: Int64(index) * slideDurationTicks, timescale: timescale)
            adaptor.append(buffer, withPresentationTime: presentationTime)
            onProgress(Double(index + 1) / Double(images.count))
        }

        // Duplicate the final frame right before the end so the last slide displays for its full duration.
        if let lastImage = images.last,
           let lastBuffer = makePixelBuffer(from: lastImage, canvasSize: canvasSize, pool: adaptor.pixelBufferPool) {
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.01)
            }
            let endTick = Int64(images.count) * slideDurationTicks - (slideDurationTicks / 10)
            adaptor.append(lastBuffer, withPresentationTime: CMTime(value: max(0, endTick), timescale: timescale))
        }

        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting {
            semaphore.signal()
        }
        semaphore.wait()

        if writer.status != .completed {
            throw SlideshowExportError.exportFailed(writer.error?.localizedDescription ?? "Ghi file MP4 thất bại.")
        }
    }

    private static func muxAudio(
        videoURL: URL,
        audioURL: URL,
        videoDuration: Double,
        outputURL: URL
    ) async throws {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)
        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        guard let vTrack = videoTracks.first, let aTrack = audioTracks.first else {
            throw SlideshowExportError.exportFailed("Thiếu kênh video hoặc âm thanh.")
        }

        let vDurationCM = try await videoAsset.load(.duration)
        let aDurationCM = try await audioAsset.load(.duration)
        let targetDuration = CMTimeGetSeconds(vDurationCM).isFinite && CMTimeGetSeconds(vDurationCM) > 0
            ? vDurationCM
            : CMTime(seconds: videoDuration, preferredTimescale: 600)

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw SlideshowExportError.writerSetupFailed
        }

        try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: targetDuration), of: vTrack, at: .zero)

        let audioSecs = CMTimeGetSeconds(aDurationCM)
        let targetSecs = CMTimeGetSeconds(targetDuration)
        let insertedAudioDuration = (audioSecs.isFinite && audioSecs > 0)
            ? CMTime(seconds: min(audioSecs, targetSecs), preferredTimescale: 600)
            : targetDuration
        try compAudio.insertTimeRange(CMTimeRange(start: .zero, duration: insertedAudioDuration), of: aTrack, at: .zero)

        let fadeDuration = min(1.0, max(0.0, CMTimeGetSeconds(insertedAudioDuration) * 0.25))
        let params = AVMutableAudioMixInputParameters(track: compAudio)
        if fadeDuration > 0.1 {
            let fadeStart = CMTime(seconds: max(0, CMTimeGetSeconds(insertedAudioDuration) - fadeDuration), preferredTimescale: 600)
            params.setVolumeRamp(
                fromStartVolume: 1.0,
                toEndVolume: 0.0,
                timeRange: CMTimeRange(start: fadeStart, duration: CMTime(seconds: fadeDuration, preferredTimescale: 600))
            )
        }
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [params]

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw SlideshowExportError.writerSetupFailed
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously {
                switch session.status {
                case .completed:
                    continuation.resume()
                case .failed:
                    continuation.resume(throwing: SlideshowExportError.exportFailed(session.error?.localizedDescription ?? "Mux thất bại."))
                case .cancelled:
                    continuation.resume(throwing: CancellationError())
                default:
                    continuation.resume(throwing: SlideshowExportError.exportFailed("Trạng thái xuất không hợp lệ."))
                }
            }
        }
    }

    private static func makePixelBuffer(
        from image: UIImage,
        canvasSize: CGSize,
        pool: CVPixelBufferPool?
    ) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let status: CVReturn
        if let pool {
            status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        } else {
            let attrs: [CFString: Any] = [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ]
            status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                Int(canvasSize.width),
                Int(canvasSize.height),
                kCVPixelFormatType_32BGRA,
                attrs as CFDictionary,
                &pixelBuffer
            )
        }

        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: base,
                width: Int(canvasSize.width),
                height: Int(canvasSize.height),
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else {
            return nil
        }

        let bounds = CGRect(origin: .zero, size: canvasSize)
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(bounds)

        if let cgImage = image.cgImage {
            // Blurred, dimmed background fill
            let ci = CIImage(cgImage: cgImage)
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = ci
            blur.radius = 22
            if let blurredCI = blur.outputImage?.cropped(to: ci.extent),
               let blurredCG = ciContext.createCGImage(blurredCI, from: ci.extent) {
                let bgRect = AIStickerProcessor.aspectFillRect(for: image.size, in: bounds)
                ctx.draw(blurredCG, in: bgRect)
                ctx.setFillColor(UIColor.black.withAlphaComponent(0.35).cgColor)
                ctx.fill(bounds)
            }

            // Crisp aspect-fit foreground slide
            let fgRect = AIStickerProcessor.aspectFitRect(for: image.size, in: bounds)
            ctx.draw(cgImage, in: fgRect)
        }
        return buffer
    }

    private static func renderSlideImage(_ image: UIImage, maxDimension: CGFloat) -> CGImage? {
        let canvas = CGSize(width: maxDimension, height: maxDimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        let rendered = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            let fit = AIStickerProcessor.aspectFitRect(for: image.size, in: CGRect(origin: .zero, size: canvas))
            image.draw(in: fit)
        }
        return rendered.cgImage
    }
}
