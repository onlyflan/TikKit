import Foundation

public struct CleanLinkResult: Codable, Equatable, Identifiable {
    public let id: UUID
    public let originalURL: String
    public let cleanURL: String
    public let videoID: String?
    public let removedParamsCount: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        originalURL: String,
        cleanURL: String,
        videoID: String?,
        removedParamsCount: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.originalURL = originalURL
        self.cleanURL = cleanURL
        self.videoID = videoID
        self.removedParamsCount = removedParamsCount
        self.createdAt = createdAt
    }
}

public enum TikTokLinkError: LocalizedError {
    case noURLFound
    case unsupportedURL
    case networkFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noURLFound:
            return "Không tìm thấy đường link hợp lệ trong nội dung đã dán."
        case .unsupportedURL:
            return "Link này không phải link TikTok hợp lệ."
        case .networkFailed(let detail):
            return "Không thể phân giải link rút gọn: \(detail)"
        }
    }
}

public enum TikTokLinkCleaner {
    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1"

    /// Extracts the first HTTP/HTTPS URL from arbitrary shared text (e.g. TikTok share sheet copy).
    public static func extractURL(from rawText: String) -> URL? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            let matches = detector.matches(in: trimmed, options: [], range: range)
            for match in matches {
                if let url = match.url, let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    return url
                }
            }
        }

        if let direct = URL(string: trimmed),
           let scheme = direct.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return direct
        }

        return nil
    }

    public static func isTikTokURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "tiktok.com"
            || host.hasSuffix(".tiktok.com")
            || host == "douyin.com"
            || host.hasSuffix(".douyin.com")
    }

    /// Resolves redirects (vt.tiktok.com, vm.tiktok.com, /t/...) and strips all tracking/sharer query parameters.
    public static func clean(_ rawInput: String) async throws -> CleanLinkResult {
        guard let initialURL = extractURL(from: rawInput) else {
            throw TikTokLinkError.noURLFound
        }

        guard isTikTokURL(initialURL) else {
            // Still strip common tracking params if user pasted a generic URL
            let (stripped, removed) = stripTrackingParameters(from: initialURL)
            return CleanLinkResult(
                originalURL: initialURL.absoluteString,
                cleanURL: stripped.absoluteString,
                videoID: nil,
                removedParamsCount: removed
            )
        }

        let resolvedURL: URL
        if needsRedirectResolution(initialURL) {
            resolvedURL = try await resolveRedirects(for: initialURL)
        } else {
            resolvedURL = initialURL
        }

        let (strippedURL, removedCount) = stripTrackingParameters(from: resolvedURL)
        let normalizedURL = normalizeCanonicalTikTokURL(strippedURL)
        let videoID = extractVideoID(from: normalizedURL)

        let totalRemoved = max(
            removedCount,
            (URLComponents(url: initialURL, resolvingAgainstBaseURL: false)?.queryItems?.count ?? 0)
        )

        return CleanLinkResult(
            originalURL: initialURL.absoluteString,
            cleanURL: normalizedURL.absoluteString,
            videoID: videoID,
            removedParamsCount: totalRemoved
        )
    }

    /// Builds custom deep link `tikkit://import?url=...` to launch the main app from Share Extension.
    public static func makeImportDeepLink(for urlString: String) -> URL? {
        var components = URLComponents()
        components.scheme = "tikkit"
        components.host = "import"
        components.queryItems = [URLQueryItem(name: "url", value: urlString)]
        return components.url
    }

    private static func needsRedirectResolution(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        if host.hasPrefix("vt.") || host.hasPrefix("vm.") || host == "v.douyin.com" {
            return true
        }
        if path.hasPrefix("/t/") || path.hasPrefix("/z/") {
            return true
        }
        return false
    }

    private static func resolveRedirects(for url: URL) async throws -> URL {
        var currentURL = url
        let delegate = NoRedirectDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = [
            "User-Agent": mobileUserAgent,
            "Accept": "text/html,application/xhtml+xml,*/*;q=0.8"
        ]
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        for _ in 0..<6 {
            var request = URLRequest(url: currentURL)
            request.httpMethod = "HEAD"
            request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")

            let response: URLResponse
            do {
                (_, response) = try await session.data(for: request)
            } catch {
                // Retry with GET if server rejects HEAD
                var getRequest = URLRequest(url: currentURL)
                getRequest.httpMethod = "GET"
                getRequest.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")
                getRequest.setValue("bytes=0-1024", forHTTPHeaderField: "Range")
                do {
                    (_, response) = try await session.data(for: getRequest)
                } catch {
                    throw TikTokLinkError.networkFailed(error.localizedDescription)
                }
            }

            guard let http = response as? HTTPURLResponse else {
                break
            }

            // If HEAD returned 405/403, try a ranged GET once
            if (http.statusCode == 405 || http.statusCode == 403), request.httpMethod == "HEAD" {
                var getRequest = URLRequest(url: currentURL)
                getRequest.httpMethod = "GET"
                getRequest.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")
                getRequest.setValue("bytes=0-1024", forHTTPHeaderField: "Range")
                if let (_, getResp) = try? await session.data(for: getRequest),
                   let getHTTP = getResp as? HTTPURLResponse,
                   let loc = getHTTP.value(forHTTPHeaderField: "Location"),
                   let nextURL = URL(string: loc, relativeTo: currentURL)?.absoluteURL {
                    currentURL = nextURL
                    continue
                }
                break
            }

            if (300...399).contains(http.statusCode),
               let location = http.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL {
                currentURL = nextURL
                if !needsRedirectResolution(currentURL), extractVideoID(from: currentURL) != nil {
                    break
                }
            } else {
                break
            }
        }

        return currentURL
    }

    private static func stripTrackingParameters(from url: URL) -> (URL, Int) {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return (url, 0)
        }
        let removedCount = components.queryItems?.count ?? 0
        components.queryItems = nil
        components.fragment = nil
        if let clean = components.url {
            return (clean, removedCount)
        }
        return (url, removedCount)
    }

    private static func normalizeCanonicalTikTokURL(_ url: URL) -> URL {
        let path = url.path
        // Handle mobile URLs like https://m.tiktok.com/v/7123456789.html
        if let host = url.host?.lowercased(), host == "m.tiktok.com",
           path.hasPrefix("/v/") {
            let rawID = path.replacingOccurrences(of: "/v/", with: "")
                .replacingOccurrences(of: ".html", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !rawID.isEmpty, let canonical = URL(string: "https://www.tiktok.com/video/\(rawID)") {
                return canonical
            }
        }

        // Remove trailing slash for cleaner look
        var urlString = url.absoluteString
        while urlString.hasSuffix("/") && urlString.count > 10 {
            urlString.removeLast()
        }
        return URL(string: urlString) ?? url
    }

    public static func extractVideoID(from url: URL) -> String? {
        let segments = url.pathComponents
        for (index, segment) in segments.enumerated() {
            if (segment == "video" || segment == "photo" || segment == "v"),
               index + 1 < segments.count {
                let candidate = segments[index + 1].replacingOccurrences(of: ".html", with: "")
                if candidate.allSatisfy({ $0.isNumber }) && !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return nil
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // Stop automatic redirects so we inspect each Location header manually without downloading HTML bodies.
        completionHandler(nil)
    }
}
