import Foundation

public enum SupportedPlatform: String, Codable, CaseIterable, Equatable, Identifiable {
    case tiktok
    case instagram
    case youtube
    case twitterX
    case threads
    case facebook
    case generic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tiktok: return "TikTok"
        case .instagram: return "Instagram"
        case .youtube: return "YouTube"
        case .twitterX: return "X"
        case .threads: return "Threads"
        case .facebook: return "Facebook"
        case .generic: return "Web"
        }
    }

    public var iconName: String {
        switch self {
        case .tiktok: return "music.note"
        case .instagram: return "camera.fill"
        case .youtube: return "play.rectangle.fill"
        case .twitterX: return "at"
        case .threads: return "bubble.left.and.bubble.right.fill"
        case .facebook: return "f.circle.fill"
        case .generic: return "link"
        }
    }
}

public struct CleanLinkResult: Codable, Equatable, Identifiable {
    public let id: UUID
    public let originalURL: String
    public let cleanURL: String
    public let videoID: String?
    public let removedParamsCount: Int
    public let createdAt: Date
    public let platform: SupportedPlatform

    public init(
        id: UUID = UUID(),
        originalURL: String,
        cleanURL: String,
        videoID: String?,
        removedParamsCount: Int,
        createdAt: Date = Date(),
        platform: SupportedPlatform? = nil
    ) {
        self.id = id
        self.originalURL = originalURL
        self.cleanURL = cleanURL
        self.videoID = videoID
        self.removedParamsCount = removedParamsCount
        self.createdAt = createdAt
        if let platform {
            self.platform = platform
        } else if let url = URL(string: cleanURL) ?? URL(string: originalURL) {
            self.platform = TikTokLinkCleaner.detectPlatform(for: url)
        } else {
            self.platform = .generic
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case originalURL
        case cleanURL
        case videoID
        case removedParamsCount
        case createdAt
        case platform
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        originalURL = try container.decode(String.self, forKey: .originalURL)
        cleanURL = try container.decode(String.self, forKey: .cleanURL)
        videoID = try container.decodeIfPresent(String.self, forKey: .videoID)
        removedParamsCount = try container.decode(Int.self, forKey: .removedParamsCount)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        if let decodedPlatform = try container.decodeIfPresent(SupportedPlatform.self, forKey: .platform) {
            platform = decodedPlatform
        } else if let url = URL(string: cleanURL) ?? URL(string: originalURL) {
            platform = TikTokLinkCleaner.detectPlatform(for: url)
        } else {
            platform = .generic
        }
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

    private static let commonTrackingParamNames: Set<String> = [
        "igsh", "igshid", "fbclid", "gclid", "dclid", "msclkid", "twclid",
        "si", "feature", "pp", "ref", "ref_src", "ref_url", "source",
        "mibextid", "rdid", "share_url", "share_id", "is_from_webapp",
        "sender_device", "sender_web_id", "_r", "_t", "checksum",
        "sec_user_id", "user_id", "u_code", "preview_pb", "share_app_id",
        "share_link_id", "social_sharing", "tt_from"
    ]

    private static let youtubeKeepParamNames: Set<String> = [
        "v", "t", "list", "index"
    ]

    private static let twitterTrackingExtraNames: Set<String> = [
        "s", "t"
    ]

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

    public static func detectPlatform(for url: URL) -> SupportedPlatform {
        guard let host = url.host?.lowercased() else { return .generic }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com")
            || host == "douyin.com" || host.hasSuffix(".douyin.com") {
            return .tiktok
        }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") || host == "instagr.am" {
            return .instagram
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" {
            return .youtube
        }
        if host == "x.com" || host.hasSuffix(".x.com")
            || host == "twitter.com" || host.hasSuffix(".twitter.com") {
            return .twitterX
        }
        if host == "threads.net" || host.hasSuffix(".threads.net")
            || host == "threads.com" || host.hasSuffix(".threads.com") {
            return .threads
        }
        if host == "facebook.com" || host.hasSuffix(".facebook.com") || host == "fb.watch" {
            return .facebook
        }
        return .generic
    }

    public static func isTikTokURL(_ url: URL) -> Bool {
        detectPlatform(for: url) == .tiktok
    }

    public static func supportsMediaDownload(_ url: URL) -> Bool {
        switch detectPlatform(for: url) {
        case .tiktok, .instagram, .youtube, .twitterX, .threads, .facebook:
            return true
        case .generic:
            return false
        }
    }

    /// Resolves redirects (for short TikTok/Douyin links) and strips tracking parameters per platform.
    public static func clean(_ rawInput: String) async throws -> CleanLinkResult {
        guard let initialURL = extractURL(from: rawInput) else {
            throw TikTokLinkError.noURLFound
        }

        let initialPlatform = detectPlatform(for: initialURL)
        guard initialPlatform == .tiktok else {
            return cleanNonTikTokURL(initialURL, platform: initialPlatform)
        }

        let resolvedURL: URL
        if needsRedirectResolution(initialURL) {
            resolvedURL = try await resolveRedirects(for: initialURL)
        } else {
            resolvedURL = initialURL
        }

        let (strippedURL, removedCount) = stripAllQueryAndFragment(from: resolvedURL)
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
            removedParamsCount: totalRemoved,
            platform: .tiktok
        )
    }

    /// Deterministic synchronous cleaning helper for non-TikTok platforms and unit tests.
    static func cleanNonTikTokURL(_ url: URL, platform: SupportedPlatform? = nil) -> CleanLinkResult {
        let detected = platform ?? detectPlatform(for: url)
        let (stripped, removed) = stripTrackingParameters(from: url, platform: detected)
        return CleanLinkResult(
            originalURL: url.absoluteString,
            cleanURL: stripped.absoluteString,
            videoID: nil,
            removedParamsCount: removed,
            platform: detected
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

    private static func stripAllQueryAndFragment(from url: URL) -> (URL, Int) {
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

    static func stripTrackingParameters(from url: URL, platform: SupportedPlatform) -> (URL, Int) {
        if platform == .tiktok {
            return stripAllQueryAndFragment(from: url)
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return (url, 0)
        }

        let originalItems = components.queryItems ?? []
        var kept: [URLQueryItem] = []
        var removedCount = 0

        for item in originalItems {
            let lower = item.name.lowercased()
            let shouldRemove: Bool
            if platform == .youtube {
                shouldRemove = !youtubeKeepParamNames.contains(lower)
            } else {
                let isPrefixTracking = lower.hasPrefix("utm_") || lower.hasPrefix("mc_") || lower.hasPrefix("ga_")
                let isKnownTracking = commonTrackingParamNames.contains(lower)
                    || (platform == .twitterX && twitterTrackingExtraNames.contains(lower))
                shouldRemove = isPrefixTracking || isKnownTracking
            }

            if shouldRemove {
                removedCount += 1
            } else {
                kept.append(item)
            }
        }

        components.queryItems = kept.isEmpty ? nil : kept
        components.fragment = nil

        if var cleanedURL = components.url {
            var str = cleanedURL.absoluteString
            while str.hasSuffix("/") && str.count > 10 && kept.isEmpty {
                str.removeLast()
            }
            cleanedURL = URL(string: str) ?? cleanedURL
            return (cleanedURL, removedCount)
        }
        return (url, removedCount)
    }

    private static func normalizeCanonicalTikTokURL(_ url: URL) -> URL {
        let path = url.path
        if let host = url.host?.lowercased(), host == "m.tiktok.com",
           path.hasPrefix("/v/") {
            let rawID = path.replacingOccurrences(of: "/v/", with: "")
                .replacingOccurrences(of: ".html", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !rawID.isEmpty, let canonical = URL(string: "https://www.tiktok.com/video/\(rawID)") {
                return canonical
            }
        }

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
        completionHandler(nil)
    }
}
