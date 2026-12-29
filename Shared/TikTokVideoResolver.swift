import Foundation

public struct ResolvedTikTokMedia: Equatable {
    public let cleanURL: String
    public let videoDownloadURL: URL
    public let title: String
    public let authorName: String
    public let coverURL: URL?
    public let durationSeconds: Double?
}

public enum VideoResolverError: LocalizedError {
    case invalidEndpoint
    case resolverFailed(String)
    case missingVideoStream
    case downloadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Địa chỉ API phân giải video không hợp lệ."
        case .resolverFailed(let msg):
            return "Không lấy được video từ link TikTok: \(msg)"
        case .missingVideoStream:
            return "Link này không chứa luồng video (có thể là ảnh slide hoặc video riêng tư)."
        case .downloadFailed(let msg):
            return "Tải video thất bại: \(msg)"
        }
    }
}

public enum TikTokVideoResolver {
    public static let defaultEndpoint = "https://www.tikwm.com/api/"
    public static let customEndpointDefaultsKey = "tikkit.customResolverEndpoint"

    public static var activeEndpoint: String {
        let saved = UserDefaults.standard.string(forKey: customEndpointDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return saved.isEmpty ? defaultEndpoint : saved
    }

    /// Resolves a clean TikTok URL to a direct MP4 download URL using TikWM API (default) or a custom endpoint.
    public static func resolveMedia(from cleanURL: String, preferHD: Bool = true) async throws -> ResolvedTikTokMedia {
        let endpoint = activeEndpoint
        if endpoint.contains("tikwm.com") {
            return try await resolveViaTikWM(cleanURL: cleanURL, endpoint: endpoint, preferHD: preferHD)
        } else {
            return try await resolveViaCobaltCompatible(cleanURL: cleanURL, endpoint: endpoint)
        }
    }

    /// Downloads the resolved MP4 stream to a temporary file on disk for native AVFoundation processing.
    public static func downloadVideo(from media: ResolvedTikTokMedia) async throws -> URL {
        var request = URLRequest(url: media.videoDownloadURL)
        request.timeoutInterval = 45
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )

        let (tempURL, response): (URL, URLResponse)
        do {
            (tempURL, response) = try await URLSession.shared.download(for: request)
        } catch {
            throw VideoResolverError.downloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoResolverError.downloadFailed("HTTP \(http.statusCode)")
        }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_video_\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    // MARK: - TikWM JSON API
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
            throw VideoResolverError.resolverFailed("HTTP \(http.statusCode)")
        }

        let decoded = try JSONDecoder().decode(TikWMResponse.self, from: data)
        guard decoded.code == 0, let payload = decoded.data else {
            throw VideoResolverError.resolverFailed(decoded.msg ?? "API trả về lỗi không xác định.")
        }

        let rawVideoString = (preferHD ? payload.hdplay : nil) ?? payload.play ?? payload.wmplay
        guard let rawVideoString, !rawVideoString.isEmpty else {
            throw VideoResolverError.missingVideoStream
        }

        let videoURL: URL
        if rawVideoString.hasPrefix("http") {
            guard let absolute = URL(string: rawVideoString) else {
                throw VideoResolverError.missingVideoStream
            }
            videoURL = absolute
        } else {
            guard let relative = URL(string: "https://www.tikwm.com\(rawVideoString)") else {
                throw VideoResolverError.missingVideoStream
            }
            videoURL = relative
        }

        let coverURL: URL? = payload.cover.flatMap { coverStr in
            if coverStr.hasPrefix("http") {
                return URL(string: coverStr)
            }
            return URL(string: "https://www.tikwm.com\(coverStr)")
        }

        let author = payload.author?.nickname
            ?? payload.author?.unique_id.map { "@\($0)" }
            ?? "TikTok Creator"

        return ResolvedTikTokMedia(
            cleanURL: cleanURL,
            videoDownloadURL: videoURL,
            title: payload.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "TikTok Video",
            authorName: author,
            coverURL: coverURL,
            durationSeconds: payload.duration.map { Double($0) }
        )
    }

    // MARK: - Self-hosted Cobalt-compatible API (POST JSON {"url": "..."})
    private static func resolveViaCobaltCompatible(
        cleanURL: String,
        endpoint: String
    ) async throws -> ResolvedTikTokMedia {
        guard let endpointURL = URL(string: endpoint) else {
            throw VideoResolverError.invalidEndpoint
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let body: [String: Any] = [
            "url": cleanURL,
            "videoQuality": "720",
            "tiktokFullAudio": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoResolverError.resolverFailed("HTTP \(http.statusCode)")
        }

        let decoded = try JSONDecoder().decode(CobaltResponse.self, from: data)
        guard let urlStr = decoded.url, let videoURL = URL(string: urlStr) else {
            throw VideoResolverError.resolverFailed(decoded.error?.code ?? "Không nhận được URL video.")
        }

        return ResolvedTikTokMedia(
            cleanURL: cleanURL,
            videoDownloadURL: videoURL,
            title: decoded.filename ?? "TikTok Video",
            authorName: "TikTok",
            coverURL: nil,
            durationSeconds: nil
        )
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
    let author: TikWMAuthor?
}

private struct TikWMAuthor: Decodable {
    let unique_id: String?
    let nickname: String?
}

private struct CobaltResponse: Decodable {
    let status: String?
    let url: String?
    let filename: String?
    let error: CobaltError?
}

private struct CobaltError: Decodable {
    let code: String?
}
