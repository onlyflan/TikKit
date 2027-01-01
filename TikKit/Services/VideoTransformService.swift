import AVFoundation
import CoreImage
import Foundation
import UIKit

struct VideoTransformConfig: Equatable, Sendable {
    var startTime: Double = 0
    var endTime: Double = 0
    var transform: MediaTransform = .identity
    var colorFilter: MediaColorFilter = .none
    var speed: Double = 1.0
    var muteAudio: Bool = false

    var hasAnyEdit: Bool {
        !transform.isIdentity || colorFilter != .none || abs(speed - 1.0) > 0.01 || muteAudio
    }
}

struct VideoTransformResult {
    let fileURL: URL
    let duration: Double
    let fileSizeBytes: Int
    let dimensions: CGSize
}

enum VideoTransformError: LocalizedError {
    case invalidRange
    case missingVideoTrack
    case exportSessionFailed
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidRange:
            return "Khoảng thời gian cắt video không hợp lệ (tối thiểu 0.2 giây)."
        case .missingVideoTrack:
            return "Không tìm thấy kênh hình ảnh trong video này."
        case .exportSessionFailed:
            return "Không thể khởi tạo trình xuất video MP4."
        case .exportFailed(let msg):
            return "Xuất video thất bại: \(msg)"
        }
    }
}

enum VideoTransformService {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Clamps start/end seconds to valid bounds within the source duration.
    static func clampedRange(start: Double, end: Double, duration: Double) -> (start: Double, end: Double) {
        let safeDuration = max(0, duration)
        let safeStart = max(0, min(start, safeDuration))
        let rawEnd = end > 0 ? end : safeDuration
        let safeEnd = max(safeStart, min(rawEnd, safeDuration))
        return (safeStart, safeEnd)
    }

    /// Computes upright display dimensions after preferredTrackTransform and MediaTransform, rounded to even H.264 dimensions.
    static func evenRenderSize(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        mediaTransform: MediaTransform
    ) -> CGSize {
        let orientedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let baseSize = CGSize(width: abs(orientedRect.width), height: abs(orientedRect.height))
        let rotated = mediaTransform.transformedSize(for: baseSize)
        let evenW = max(16, (Int(rotated.width.rounded()) / 2) * 2)
        let evenH = max(16, (Int(rotated.height.rounded()) / 2) * 2)
        return CGSize(width: evenW, height: evenH)
    }

    /// Exports a transformed MP4 (rotate, flip, filter, trim, speed, mute) with live progress and cancellation support.
    static func export(
        videoURL: URL,
        config: VideoTransformConfig,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> VideoTransformResult {
        let asset = AVURLAsset(url: videoURL)
        let durationCM = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(durationCM)
        guard totalSeconds.isFinite, totalSeconds > 0 else {
            throw VideoTransformError.invalidRange
        }

        let range = clampedRange(start: config.startTime, end: config.endTime, duration: totalSeconds)
        let clipDuration = range.end - range.start
        guard clipDuration >= 0.2 else {
            throw VideoTransformError.invalidRange
        }

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw VideoTransformError.missingVideoTrack
        }

        let naturalSize = try await sourceVideoTrack.load(.naturalSize)
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        let nominalFPS = try await sourceVideoTrack.load(.nominalFrameRate)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw VideoTransformError.exportSessionFailed
        }

        let startCM = CMTime(seconds: range.start, preferredTimescale: 600)
        let clipCM = CMTime(seconds: clipDuration, preferredTimescale: 600)
        let sourceTimeRange = CMTimeRange(start: startCM, duration: clipCM)

        try compVideo.insertTimeRange(sourceTimeRange, of: sourceVideoTrack, at: .zero)
        compVideo.preferredTransform = preferredTransform

        if !config.muteAudio, let sourceAudioTrack = audioTracks.first,
           let compAudio = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compAudio.insertTimeRange(sourceTimeRange, of: sourceAudioTrack, at: .zero)
        }

        let safeSpeed = max(0.25, min(4.0, config.speed))
        let outputDuration = clipDuration / safeSpeed
        if abs(safeSpeed - 1.0) > 0.01 {
            let insertedRange = CMTimeRange(start: .zero, duration: clipCM)
            let targetCM = CMTime(seconds: outputDuration, preferredTimescale: 600)
            composition.scaleTimeRange(insertedRange, toDuration: targetCM)
        }

        let renderSize = evenRenderSize(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            mediaTransform: config.transform
        )

        var videoComposition: AVMutableVideoComposition?
        if !config.transform.isIdentity || config.colorFilter != .none {
            let mediaTransform = config.transform
            let colorFilter = config.colorFilter
            let targetSize = renderSize
            let targetBounds = CGRect(origin: .zero, size: targetSize)

            let vc = AVMutableVideoComposition(asset: composition) { request in
                let transformed = mediaTransform.apply(to: request.sourceImage)
                let filtered = colorFilter.apply(to: transformed)
                let ext = filtered.extent

                let finalImage: CIImage
                if ext.width > 0, ext.height > 0,
                   (abs(ext.width - targetSize.width) > 0.5 || abs(ext.height - targetSize.height) > 0.5) {
                    let sx = targetSize.width / ext.width
                    let sy = targetSize.height / ext.height
                    finalImage = filtered
                        .transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
                        .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                        .cropped(to: targetBounds)
                } else {
                    finalImage = filtered.cropped(to: targetBounds)
                }

                request.finish(with: finalImage, context: Self.ciContext)
            }
            vc.renderSize = targetSize
            let clampedFPS = Int32(max(24, min(60, nominalFPS > 1 ? nominalFPS.rounded() : 30)))
            vc.frameDuration = CMTime(value: 1, timescale: clampedFPS)
            videoComposition = vc
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_edited_\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw VideoTransformError.exportSessionFailed
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.videoComposition = videoComposition

        let progressTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                let p = Double(session.progress)
                if p.isFinite {
                    onProgress(min(0.99, max(0, p)))
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }

        defer { progressTask.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: CancellationError())
                    case .failed:
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(
                            throwing: VideoTransformError.exportFailed(
                                session.error?.localizedDescription ?? "Không rõ nguyên nhân."
                            )
                        )
                    default:
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(
                            throwing: VideoTransformError.exportFailed("Trạng thái xuất không hợp lệ.")
                        )
                    }
                }
            }
        } onCancel: {
            session.cancelExport()
        }

        onProgress(1.0)
        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let fileSize = (attrs[.size] as? Int) ?? 0
        return VideoTransformResult(
            fileURL: outputURL,
            duration: outputDuration,
            fileSizeBytes: fileSize,
            dimensions: renderSize
        )
    }
}
