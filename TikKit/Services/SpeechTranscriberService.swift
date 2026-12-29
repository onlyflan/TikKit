import AVFoundation
import Foundation
import Speech

enum SpeechLanguage: String, CaseIterable, Identifiable {
    case vietnamese = "vi-VN"
    case english = "en-US"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        }
    }
}

enum SpeechTranscriberError: LocalizedError {
    case permissionDenied
    case recognizerUnavailable
    case noAudioAvailable
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Chưa cấp quyền Nhận diện giọng nói. Hãy bật trong Cài đặt → TikKit → Nhận diện giọng nói."
        case .recognizerUnavailable:
            return "Bộ nhận diện giọng nói hiện không khả dụng cho ngôn ngữ này. Hãy kiểm tra kết nối mạng hoặc thử ngôn ngữ khác."
        case .noAudioAvailable:
            return "Không tìm thấy âm thanh để tách lời thoại."
        case .recognitionFailed(let msg):
            return "Tách lời thoại thất bại: \(msg)"
        }
    }
}

enum SpeechTranscriberService {
    static func transcribe(
        audioOrVideoURL: URL,
        language: SpeechLanguage,
        preferOnDevice: Bool,
        onPartialUpdate: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let authStatus = await requestAuthorization()
        guard authStatus == .authorized else {
            throw SpeechTranscriberError.permissionDenied
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.rawValue)),
              recognizer.isAvailable else {
            throw SpeechTranscriberError.recognizerUnavailable
        }

        // Convert video files to lightweight M4A first so SFSpeechURLRecognitionRequest reads audio reliably.
        let ext = audioOrVideoURL.pathExtension.lowercased()
        let isVideo = ["mp4", "mov", "m4v"].contains(ext)
        let targetURL: URL
        var tempAudioURL: URL?

        if isVideo {
            do {
                let extracted = try await AudioExportService.extractAudioToM4A(
                    from: audioOrVideoURL,
                    suggestedTitle: "tikkit_speech_\(UUID().uuidString.prefix(8))"
                )
                targetURL = extracted.fileURL
                tempAudioURL = extracted.fileURL
            } catch AudioExportError.noAudioTrack {
                throw SpeechTranscriberError.noAudioAvailable
            } catch {
                targetURL = audioOrVideoURL
            }
        } else {
            targetURL = audioOrVideoURL
        }

        defer {
            if let tempAudioURL {
                try? FileManager.default.removeItem(at: tempAudioURL)
            }
        }

        let request = SFSpeechURLRecognitionRequest(url: targetURL)
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if preferOnDevice && recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let taskBox = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let guardBox = ResumeGuard(continuation: continuation)

                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result {
                        let text = result.bestTranscription.formattedString
                        if !text.isEmpty {
                            guardBox.updateLatestText(text)
                            onPartialUpdate(text)
                        }
                        if result.isFinal {
                            guardBox.resume(returning: text)
                            return
                        }
                    }

                    if let error {
                        // If we already got useful partial text, prefer returning it rather than failing completely.
                        if let partial = guardBox.latestTextIfNonEmpty {
                            guardBox.resume(returning: partial)
                        } else {
                            guardBox.resume(throwing: SpeechTranscriberError.recognitionFailed(error.localizedDescription))
                        }
                    }
                }
                taskBox.setTask(task)
            }
        } onCancel: {
            taskBox.cancel()
        }
    }

    private static func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}

private final class ResumeGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var latestText = ""
    private let continuation: CheckedContinuation<String, Error>

    init(continuation: CheckedContinuation<String, Error>) {
        self.continuation = continuation
    }

    func updateLatestText(_ text: String) {
        lock.lock()
        latestText = text
        lock.unlock()
    }

    var latestTextIfNonEmpty: String? {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = latestText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func resume(returning value: String) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        continuation.resume(returning: value)
    }

    func resume(throwing error: Error) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        continuation.resume(throwing: error)
    }
}

private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: SFSpeechRecognitionTask?

    func setTask(_ task: SFSpeechRecognitionTask) {
        lock.lock()
        self.task = task
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let current = task
        lock.unlock()
        current?.cancel()
    }
}
