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
    case exportSessionUnavailable
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noAudioSource:
            return "Chưa có nguồn video hoặc nhạc để tách âm thanh."
        case .noAudioTrack:
            return "Video này không có kênh âm thanh."
        case .exportSessionUnavailable:
            return "Không thể khởi tạo trình trích xuất âm thanh của iOS."
        case .exportFailed(let msg):
            return "Trích xuất âm thanh thất bại: \(msg)"
        }
    }
}

enum AudioExportService {
    /// Downloads original MP3 from TikTok if available, or extracts audio on-device from local video as M4A.
    static func exportAudio(
        remoteMusicURL: URL?,
        localVideoURL: URL?,
        suggestedTitle: String
    ) async throws -> ExportedAudioResult {
        let baseName = sanitizeFileName(suggestedTitle)

        // 1. Prefer direct original MP3 stream from TikTok when available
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
                // Fall back to local audio track extraction if direct music download fails
                if localVideoURL == nil {
                    throw error
                }
            }
        }

        // 2. Fallback: Extract audio track locally from the video file (works offline for Photos videos too!)
        guard let localVideoURL else {
            throw AudioExportError.noAudioSource
        }

        let asset = AVURLAsset(url: localVideoURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw AudioExportError.noAudioTrack
        }

        let fileName = "\(baseName).m4a"
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let exportSession = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetAppleM4A
        ) else {
            throw AudioExportError.exportSessionUnavailable
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .m4a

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
            displayTitle: suggestedTitle.isEmpty ? "Âm thanh trích xuất" : suggestedTitle,
            formatLabel: "M4A",
            fileSizeBytes: size
        )
    }

    private static func sanitizeFileName(_ raw: String) -> String {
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
