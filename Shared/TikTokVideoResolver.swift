import Foundation

public struct ResolvedTikTokMedia: Equatable {
    public let cleanURL: String
    public let videoDownloadURL: URL?
    public let imageURLs: [URL]
    public let musicDownloadURL: URL?
    public let musicTitle: String?
    public let musicAuthor: String?
    public let title: String
    public let authorName: String
    public let coverURL: URL?
    public let durationSeconds: Double?

    public var isPhotoSlideshow: Bool {
        !imageURLs.isEmpty
    }
}

public enum VideoResolverError: LocalizedError {
    case invalidEndpoint
    case resolverFailed(String)
    case missingVideoStream
    case downloadFailed(String)
    case requiresCustomResolver(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Địa chỉ API phân giải video không hợp lệ."
        case .resolverFailed(let msg):
            return "Không lấy được nội dung từ link: \(msg)"
        case .missingVideoStream:
            return "Link này không chứa video hoặc ảnh slide (có thể là nội dung riêng tư)."
        case .downloadFailed(let msg):
            return "Tải tệp thất bại: \(msg)"
        case .requiresCustomResolver(let platformName):
            return "Đã làm sạch link \(platformName)! Để tải video từ \(platformName), hãy nhập URL Cobalt tự host trong Cài đặt."
        }
    }
}

public enum TikTokVideoResolver {
    public static let defaultEndpoint = "https://www.tikwm.com/api/"
    public static let customEndpointDefaultsKey = "tikkit.customResolverEndpoint"
    public static let enableFallbackDefaultsKey = "tikkit.enableFallbackResolver"
    public static let customAPIKeyAccount = "cobalt_api_key"

    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    public static var activeEndpoint: String {
        let saved = UserDefaults.standard.string(forKey: customEndpointDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return saved.isEmpty ? defaultEndpoint : saved
    }

    public static var isFallbackEnabled: Bool {
        if UserDefaults.standard.object(forKey: enableFallbackDefaultsKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: enableFallbackDefaultsKey)
    }

    public static var activeCobaltAPIKey: String? {
        guard let key = KeychainHelper.read(account: customAPIKeyAccount)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return nil
        }
        return key
    }

    /// Resolves a clean URL using Cobalt (if configured) with optional fallback to TikWM for TikTok links.
    public static func resolveMedia(from cleanURL: String, preferHD: Bool = true) async throws -> ResolvedTikTokMedia {
        let endpoint = activeEndpoint
        let isTikTok = URL(string: cleanURL).map { TikTokLinkCleaner.isTikTokURL($0) } ?? true
        let platformName = URL(string: cleanURL).map { TikTokLinkCleaner.detectPlatform(for: $0).displayName } ?? "Web"

        if endpoint.contains("tikwm.com") {
            guard isTikTok else {
                throw VideoResolverError.requiresCustomResolver(platformName)
            }
            return try await resolveViaTikWMWithRetry(cleanURL: cleanURL, endpoint: endpoint, preferHD: preferHD)
        } else {
            do {
                return try await resolveViaCobaltCompatible(
                    cleanURL: cleanURL,
                    endpoint: endpoint,
                    preferHD: preferHD,
                    apiKey: activeCobaltAPIKey
                )
            } catch {
                if error is CancellationError { throw error }
                if isFallbackEnabled && isTikTok {
                    return try await resolveViaTikWMWithRetry(
                        cleanURL: cleanURL,
                        endpoint: defaultEndpoint,
                        preferHD: preferHD
                    )
                }
                throw error
            }
        }
    }

    /// Downloads the resolved MP4 stream to a temporary file on disk with progress reporting and Task cancellation.
    public static func downloadVideo(
        from media: ResolvedTikTokMedia,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard let videoURL = media.videoDownloadURL else {
            throw VideoResolverError.missingVideoStream
        }
        return try await downloadFile(
            from: videoURL,
            fileName: "tikkit_video_\(UUID().uuidString).mp4",
            onProgress: onProgress
        )
    }

    /// Downloads the resolved MP3 audio track directly to a temporary file.
    public static func downloadAudio(
        from audioURL: URL,
        fileName: String,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        try await downloadFile(from: audioURL, fileName: fileName, onProgress: onProgress)
    }

    /// Downloads raw image bytes for a TikTok photo slideshow item.
    public static func downloadImageData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError { throw error }
            throw VideoResolverError.downloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoResolverError.downloadFailed("HTTP \(http.statusCode)")
        }

        guard !data.isEmpty else {
            throw VideoResolverError.downloadFailed("Dữ liệu ảnh trống.")
        }
        return data
    }

    /// Downloads a slide image to a temporary file preserving the detected format extension.
    public static func downloadImageToTemp(from url: URL, index: Int) async throws -> URL {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError { throw error }
            throw VideoResolverError.downloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoResolverError.downloadFailed("HTTP \(http.statusCode)")
        }

        let mime = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let ext: String
        if mime.contains("png") {
            ext = "png"
        } else if mime.contains("webp") {
            ext = "webp"
        } else if mime.contains("heic") {
            ext = "heic"
        } else {
            ext = "jpg"
        }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_slide_\(index)_\(UUID().uuidString).\(ext)")
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private static func downloadFile(
        from remoteURL: URL,
        fileName: String,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 60
        request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")

        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        let delegate = ProgressDownloadDelegate(destinationURL: destination, onProgress: onProgress)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let taskBox = DownloadTaskBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.setContinuation(continuation)
                let task = session.downloadTask(with: request)
                taskBox.setTask(task)
                task.resume()
            }
        } onCancel: {
            taskBox.cancel()
        }
    }

    // MARK: - TikWM JSON API with Transient Retry

    private static func resolveViaTikWMWithRetry(
        cleanURL: String,
        endpoint: String,
        preferHD: Bool
    ) async throws -> ResolvedTikTokMedia {
        do {
            return try await resolveViaTikWM(cleanURL: cleanURL, endpoint: endpoint, preferHD: preferHD)
        } catch let err as TikWMRetryableError {
            try await Task.sleep(nanoseconds: 1_100_000_000)
            try Task.checkCancellation()
            do {
                return try await resolveViaTikWM(cleanURL: cleanURL, endpoint: endpoint, preferHD: preferHD)
            } catch let retryErr as TikWMRetryableError {
                throw VideoResolverError.resolverFailed(retryErr.message)
            } catch {
                throw error.localizedDescription.isEmpty ? VideoResolverError.resolverFailed(err.message) : error
            }
        }
    }

    private static func resolveViaTikWM(
        cleanURL: String,
        endpoint: String,
        preferHD: Bool
    ) async throws -> ResolvedTikTokMedia {
        guard var components = URLComponents(string: endpoint) else {
            throw VideoResolverError.invalidEndpoint
        }
        components.queryItems = [
            URLQueryItem(name: "url", value: cleanURL),
            URLQueryItem(name: "hd", value: preferHD ? "1" : "0")
        ]
        guard let requestURL = components.url else {
            throw VideoResolverError.invalidEndpoint
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if http.statusCode == 429 || (500...599).contains(http.statusCode) {
                throw TikWMRetryableError(message: "HTTP \(http.statusCode)")
            }
            throw VideoResolverError.resolverFailed("HTTP \(http.statusCode)")
        }

        return try parseTikWMResponse(data: data, cleanURL: cleanURL, preferHD: preferHD)
    }

    static func parseTikWMResponse(
        data: Data,
        cleanURL: String,
        preferHD: Bool
    ) throws -> ResolvedTikTokMedia {
        let decoded = try JSONDecoder().decode(TikWMResponse.self, from: data)
        if decoded.code == -1 {
            throw TikWMRetryableError(message: decoded.msg ?? "TikWM bị giới hạn tốc độ tạm thời.")
        }
        guard decoded.code == 0, let payload = decoded.data else {
            throw VideoResolverError.resolverFailed(decoded.msg ?? "API trả về lỗi không xác định.")
        }

        let rawMusicString = payload.music_info?.play ?? payload.music
        let musicURL = rawMusicString.flatMap { normalizeTikWMURL($0) }
        let coverURL = payload.cover.flatMap { normalizeTikWMURL($0) }

        let author = payload.author?.nickname
            ?? payload.author?.unique_id.map { "@\($0)" }
            ?? "TikTok Creator"

        let imageURLs = (payload.images ?? []).compactMap { normalizeTikWMURL($0) }
        if !imageURLs.isEmpty {
            return ResolvedTikTokMedia(
                cleanURL: cleanURL,
                videoDownloadURL: nil,
                imageURLs: imageURLs,
                musicDownloadURL: musicURL,
                musicTitle: payload.music_info?.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                musicAuthor: payload.music_info?.author?.trimmingCharacters(in: .whitespacesAndNewlines),
                title: payload.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "TikTok Slide",
                authorName: author,
                coverURL: coverURL ?? imageURLs.first,
                durationSeconds: payload.duration.map { Double($0) }
            )
        }

        let rawVideoString = (preferHD ? payload.hdplay : nil) ?? payload.play ?? payload.wmplay
        guard let rawVideoString, !rawVideoString.isEmpty,
              let videoURL = normalizeTikWMURL(rawVideoString) else {
            throw VideoResolverError.missingVideoStream
        }

        return ResolvedTikTokMedia(
            cleanURL: cleanURL,
            videoDownloadURL: videoURL,
            imageURLs: [],
            musicDownloadURL: musicURL,
            musicTitle: payload.music_info?.title?.trimmingCharacters(in: .whitespacesAndNewlines),
            musicAuthor: payload.music_info?.author?.trimmingCharacters(in: .whitespacesAndNewlines),
            title: payload.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "TikTok Video",
            authorName: author,
            coverURL: coverURL,
            durationSeconds: payload.duration.map { Double($0) }
        )
    }

    static func normalizeTikWMURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidateString: String
        if trimmed.hasPrefix("http") {
            candidateString = trimmed
        } else {
            candidateString = "https://www.tikwm.com\(trimmed)"
        }

        guard var components = URLComponents(string: candidateString) else {
            return URL(string: candidateString)
        }
        // Upgrade known CDN/API hosts to HTTPS since ATS blocks insecure arbitrary public HTTP loads.
        if components.scheme?.lowercased() == "http",
           let host = components.host?.lowercased(),
           host.contains("tikwm.com") || host.contains("tiktokcdn.com") || host.contains("tiktokv.com") {
            components.scheme = "https"
        }
        return components.url ?? URL(string: candidateString)
    }

    // MARK: - Self-hosted Cobalt v10+ Compatible API

    private static func resolveViaCobaltCompatible(
        cleanURL: String,
        endpoint: String,
        preferHD: Bool,
        apiKey: String?
    ) async throws -> ResolvedTikTokMedia {
        guard let endpointURL = URL(string: endpoint) else {
            throw VideoResolverError.invalidEndpoint
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Api-Key \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "url": cleanURL,
            "videoQuality": preferHD ? "1080" : "720",
            "tiktokFullAudio": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoResolverError.resolverFailed("HTTP \(http.statusCode)")
        }

        return try parseCobaltResponse(data: data, cleanURL: cleanURL)
    }

    static func parseCobaltResponse(data: Data, cleanURL: String) throws -> ResolvedTikTokMedia {
        let decoded = try JSONDecoder().decode(CobaltResponse.self, from: data)
        let platformLabel = URL(string: cleanURL).map { TikTokLinkCleaner.detectPlatform(for: $0).displayName } ?? "Video"

        if decoded.status == "error" {
            throw VideoResolverError.resolverFailed(decoded.error?.code ?? "Cobalt trả về lỗi.")
        }

        if decoded.status == "picker", let pickerItems = decoded.picker {
            let photoURLs = pickerItems.compactMap { item -> URL? in
                guard item.type == nil || item.type == "photo",
                      let urlStr = item.url else {
                    return nil
                }
                return URL(string: urlStr)
            }
            if !photoURLs.isEmpty {
                return ResolvedTikTokMedia(
                    cleanURL: cleanURL,
                    videoDownloadURL: nil,
                    imageURLs: photoURLs,
                    musicDownloadURL: decoded.audio.flatMap { URL(string: $0) },
                    musicTitle: nil,
                    musicAuthor: nil,
                    title: decoded.filename ?? "\(platformLabel) Slide",
                    authorName: platformLabel,
                    coverURL: photoURLs.first,
                    durationSeconds: nil
                )
            }

            if let firstVideo = pickerItems.first(where: { $0.type == "video" && $0.url != nil }),
               let videoStr = firstVideo.url,
               let videoURL = URL(string: videoStr) {
                return ResolvedTikTokMedia(
                    cleanURL: cleanURL,
                    videoDownloadURL: videoURL,
                    imageURLs: [],
                    musicDownloadURL: decoded.audio.flatMap { URL(string: $0) },
                    musicTitle: nil,
                    musicAuthor: nil,
                    title: decoded.filename ?? "\(platformLabel) Video",
                    authorName: platformLabel,
                    coverURL: firstVideo.thumb.flatMap { URL(string: $0) },
                    durationSeconds: nil
                )
            }
        }

        // Handles Cobalt v10 "tunnel", "redirect", and legacy direct responses.
        guard let urlStr = decoded.url, let videoURL = URL(string: urlStr) else {
            throw VideoResolverError.resolverFailed(decoded.error?.code ?? "Không nhận được URL video.")
        }

        return ResolvedTikTokMedia(
            cleanURL: cleanURL,
            videoDownloadURL: videoURL,
            imageURLs: [],
            musicDownloadURL: decoded.audio.flatMap { URL(string: $0) },
            musicTitle: nil,
            musicAuthor: nil,
            title: decoded.filename ?? "\(platformLabel) Video",
            authorName: platformLabel,
            coverURL: nil,
            durationSeconds: nil
        )
    }
}

private struct TikWMRetryableError: Error {
    let message: String
}

private final class DownloadTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?

    func setTask(_ task: URLSessionDownloadTask) {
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

private final class ProgressDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: (@Sendable (Double) -> Void)?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var didFinish = false

    init(destinationURL: URL, onProgress: (@Sendable (Double) -> Void)?) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
    }

    func setContinuation(_ continuation: CheckedContinuation<URL, Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    private func complete(_ result: Result<URL, Error>) {
        lock.lock()
        guard !didFinish, let continuation else {
            lock.unlock()
            return
        }
        didFinish = true
        self.continuation = nil
        lock.unlock()
        continuation.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress?(progress)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            complete(.failure(VideoResolverError.downloadFailed("HTTP \(http.statusCode)")))
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try? FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            onProgress?(1.0)
            complete(.success(destinationURL))
        } catch {
            complete(.failure(VideoResolverError.downloadFailed(error.localizedDescription)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            complete(.failure(CancellationError()))
        } else {
            complete(.failure(VideoResolverError.downloadFailed(error.localizedDescription)))
        }
    }
}

private struct TikWMResponse: Decodable {
    let code: Int
    let msg: String?
    let data: TikWMData?
}

private struct TikWMData: Decodable {
    let title: String?
    let cover: String?
    let duration: Int?
    let play: String?
    let hdplay: String?
    let wmplay: String?
    let music: String?
    let music_info: TikWMMusicInfo?
    let author: TikWMAuthor?
    let images: [String]?
}

private struct TikWMMusicInfo: Decodable {
    let title: String?
    let author: String?
    let play: String?
}

private struct TikWMAuthor: Decodable {
    let unique_id: String?
    let nickname: String?
}

private struct CobaltResponse: Decodable {
    let status: String?
    let url: String?
    let audio: String?
    let filename: String?
    let picker: [CobaltPickerItem]?
    let error: CobaltError?
}

private struct CobaltPickerItem: Decodable {
    let type: String?
    let url: String?
    let thumb: String?
}

private struct CobaltError: Decodable {
    let code: String?
}
