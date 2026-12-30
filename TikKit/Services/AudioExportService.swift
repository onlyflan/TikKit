import AVFoundation
import Foundation

struct ExportedAudioResult: Equatable {
    let fileURL: URL
    let fileName: String
    let displayTitle: String
    let formatLabel: String
    let fileSizeBytes: Int
}

enum AudioExportError: LocalizedError {
    case noAudioSource
    case noAudioTrack
    case invalidTrimRange
    case exportSessionUnavailable
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noAudioSource:
            return "Chưa có nguồn video hoặc nhạc để tách âm thanh."
        case .noAudioTrack:
            return "Video/tệp này không có kênh âm thanh."
        case .invalidTrimRange:
            return "Đoạn cắt âm thanh phải dài tối thiểu 0.5 giây."
        case .exportSessionUnavailable:
            return "Không thể khởi tạo trình trích xuất âm thanh của iOS."
        case .exportFailed(let msg):
            return "Trích xuất âm thanh thất bại: \(msg)"
        }
    }
}

enum AudioExportService {
    /// Returns the exact duration in seconds of a local audio or video file.
    static func loadDuration(of url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        guard let durationCM = try? await asset.load(.duration) else { return 0 }
        let seconds = CMTimeGetSeconds(durationCM)
        return (seconds.isFinite && seconds > 0) ? seconds : 0
    }

    /// Clamps fade-in and fade-out durations so their sum never exceeds clip duration.
    static func clampFadeDurations(duration: Double, fadeIn: Double, fadeOut: Double) -> (fadeIn: Double, fadeOut: Double) {
        let safeDur = max(0, duration)
        let inDur = max(0, fadeIn)
        let outDur = max(0, fadeOut)
        let total = inDur + outDur
        guard total > safeDur, total > 0 else {
            return (inDur, outDur)
        }
        let scale = safeDur / total
        return (inDur * scale, outDur * scale)
    }

    /// Downloads original MP3 from TikTok if available, or extracts audio on-device from local video as M4A.
    static func exportAudio(
        remoteMusicURL: URL?,
        localVideoURL: URL?,
        suggestedTitle: String
    ) async throws -> ExportedAudioResult {
        let baseName = sanitizeFileName(suggestedTitle)

        if let remoteMusicURL {
            let fileName = "\(baseName).mp3"
            do {
                let downloadedURL = try await TikTokVideoResolver.downloadAudio(
                    from: remoteMusicURL,
                    fileName: "tikkit_mp3_\(UUID().uuidString)_\(fileName)"
                )
                let cleanNamedURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: cleanNamedURL.path) {
                    try? FileManager.default.removeItem(at: cleanNamedURL)
                }
                try FileManager.default.moveItem(at: downloadedURL, to: cleanNamedURL)

                let attrs = try FileManager.default.attributesOfItem(atPath: cleanNamedURL.path)
                let size = (attrs[.size] as? Int) ?? 0
                if size > 1024 {
                    return ExportedAudioResult(
                        fileURL: cleanNamedURL,
                        fileName: fileName,
                        displayTitle: suggestedTitle.isEmpty ? "Nhạc nền TikTok" : suggestedTitle,
                        formatLabel: "MP3",
                        fileSizeBytes: size
                    )
                }
            } catch {
                if localVideoURL == nil {
                    throw error
                }
            }
        }

        guard let localVideoURL else {
            throw AudioExportError.noAudioSource
        }

        return try await extractAudioToM4A(from: localVideoURL, suggestedTitle: suggestedTitle)
    }

    /// Extracts the full audio track of a local video or audio file to M4A.
    static func extractAudioToM4A(
        from sourceURL: URL,
        suggestedTitle: String
    ) async throws -> ExportedAudioResult {
        let baseName = sanitizeFileName(suggestedTitle)
        let fileName = "\(baseName).m4a"
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(fileName)
        return try await exportM4A(
            from: sourceURL,
            outputURL: outputURL,
            fileName: fileName,
            displayTitle: suggestedTitle.isEmpty ? "Âm thanh trích xuất" : suggestedTitle,
            timeRange: nil,
            fadeInSeconds: 0,
            fadeOutSeconds: 0
        )
    }

    /// Trims an MP3, M4A, or MP4 audio track into a custom clip / iPhone ringtone-ready M4A file with optional fade-in/out.
    static func trimAudio(
        sourceURL: URL,
        startTime: Double,
        endTime: Double,
        suggestedTitle: String,
        fadeInSeconds: Double = 0,
        fadeOutSeconds: Double = 0
    ) async throws -> ExportedAudioResult {
        let duration = endTime - startTime
        guard duration >= 0.5 else {
            throw AudioExportError.invalidTrimRange
        }

        let baseName = sanitizeFileName(suggestedTitle)
        let fileName = "\(baseName)_cat.m4a"
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(fileName)

        let range = CMTimeRange(
            start: CMTime(seconds: max(0, startTime), preferredTimescale: 600),
            duration: CMTime(seconds: duration, preferredTimescale: 600)
        )

        return try await exportM4A(
            from: sourceURL,
            outputURL: outputURL,
            fileName: fileName,
            displayTitle: "\(suggestedTitle.isEmpty ? "Nhạc cắt" : suggestedTitle) (Cắt)",
            timeRange: range,
            fadeInSeconds: fadeInSeconds,
            fadeOutSeconds: fadeOutSeconds
        )
    }

    private static func exportM4A(
        from sourceURL: URL,
        outputURL: URL,
        fileName: String,
        displayTitle: String,
        timeRange: CMTimeRange?,
        fadeInSeconds: Double,
        fadeOutSeconds: Double
    ) async throws -> ExportedAudioResult {
        let sourceAsset = AVURLAsset(url: sourceURL)
        let audioTracks = try await sourceAsset.loadTracks(withMediaType: .audio)
        guard let sourceAudioTrack = audioTracks.first else {
            throw AudioExportError.noAudioTrack
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        let exportAsset: AVAsset
        var audioMix: AVMutableAudioMix?

        if let timeRange, (fadeInSeconds > 0 || fadeOutSeconds > 0) {
            let composition = AVMutableComposition()
            guard let compTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw AudioExportError.exportSessionUnavailable
            }
            try compTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: .zero)

            let clipSeconds = CMTimeGetSeconds(timeRange.duration)
            let clamped = clampFadeDurations(
                duration: clipSeconds,
                fadeIn: fadeInSeconds,
                fadeOut: fadeOutSeconds
            )

            let params = AVMutableAudioMixInputParameters(track: compTrack)
            if clamped.fadeIn > 0.05 {
                let inRange = CMTimeRange(
                    start: .zero,
                    duration: CMTime(seconds: clamped.fadeIn, preferredTimescale: 600)
                )
                params.setVolumeRamp(fromStartVolume: 0.0, toEndVolume: 1.0, timeRange: inRange)
            }
            if clamped.fadeOut > 0.05 {
                let outStart = CMTime(seconds: max(0, clipSeconds - clamped.fadeOut), preferredTimescale: 600)
                let outRange = CMTimeRange(
                    start: outStart,
                    duration: CMTime(seconds: clamped.fadeOut, preferredTimescale: 600)
                )
                params.setVolumeRamp(fromStartVolume: 1.0, toEndVolume: 0.0, timeRange: outRange)
            }

            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            audioMix = mix
            exportAsset = composition
        } else {
            exportAsset = sourceAsset
        }

        guard let exportSession = AVAssetExportSession(
            asset: exportAsset,
            presetName: AVAssetExportPresetAppleM4A
        ) else {
            throw AudioExportError.exportSessionUnavailable
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .m4a
        if let audioMix {
            exportSession.audioMix = audioMix
        } else if let timeRange {
            exportSession.timeRange = timeRange
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            exportSession.exportAsynchronously {
                switch exportSession.status {
                case .completed:
                    continuation.resume()
                case .failed:
                    let msg = exportSession.error?.localizedDescription ?? "Lỗi không xác định."
                    continuation.resume(throwing: AudioExportError.exportFailed(msg))
                case .cancelled:
                    continuation.resume(throwing: AudioExportError.exportFailed("Đã huỷ quá trình tách âm thanh."))
                default:
                    continuation.resume(throwing: AudioExportError.exportFailed("Trạng thái xuất không hợp lệ."))
                }
            }
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let size = (attrs[.size] as? Int) ?? 0
        return ExportedAudioResult(
            fileURL: outputURL,
            fileName: fileName,
            displayTitle: displayTitle,
            formatLabel: "M4A",
            fileSizeBytes: size
        )
    }

    static func sanitizeFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "TikKit_Audio" }
        let forbidden = CharacterSet(charactersIn: "/:\\?*<>|\"\n\r\t")
        let cleaned = trimmed
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(cleaned.prefix(48))
        return limited.isEmpty ? "TikKit_Audio" : limited
    }
}
