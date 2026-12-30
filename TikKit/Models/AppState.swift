import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct VideoMovieTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("tikkit_picked_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

enum AppTab: Hashable {
    case home
    case gif
    case sticker
    case vault
    case history
}

@MainActor
@Observable
final class AppState {
    var selectedTab: AppTab = .home

    var inputText: String = ""
    var cleanResult: CleanLinkResult?

    var videoURL: URL?
    var videoDuration: Double = 0
    var videoTitle: String = ""
    var videoAuthor: String = ""

    var slideImageURLs: [URL] = []
    var isSavingSlides: Bool = false
    var slideSaveProgress: Double = 0

    var stickerSourceImage: UIImage?
    var stickerSourceLabel: String = ""

    var musicDownloadURL: URL?
    var musicTitle: String = ""
    var musicAuthor: String = ""
    var exportedAudio: ExportedAudioResult?
    var isExportingAudio: Bool = false

    var detectedClipboardURLBanner: Bool = false

    var isBusy: Bool = false
    var busyMessage: String = ""
    var downloadProgress: Double?
    var errorMessage: String?
    var toastMessage: String?

    var shouldOpenPhotoPicker: Bool = false

    let historyStore: HistoryStore

    @ObservationIgnored
    private let defaults: UserDefaults

    var autoCopyCleanLink: Bool {
        didSet { defaults.set(autoCopyCleanLink, forKey: Keys.autoCopyCleanLink) }
    }

    var preferHDVideo: Bool {
        didSet { defaults.set(preferHDVideo, forKey: Keys.preferHDVideo) }
    }

    var smartClipboardEnabled: Bool {
        didSet { defaults.set(smartClipboardEnabled, forKey: Keys.smartClipboard) }
    }

    var autoSaveToVault: Bool {
        didSet { defaults.set(autoSaveToVault, forKey: Keys.autoSaveToVault) }
    }

    var preferOnDeviceSpeech: Bool {
        didSet { defaults.set(preferOnDeviceSpeech, forKey: Keys.preferOnDeviceSpeech) }
    }

    var customResolverEndpoint: String {
        didSet { defaults.set(customResolverEndpoint, forKey: TikTokVideoResolver.customEndpointDefaultsKey) }
    }

    var enableFallbackResolver: Bool {
        didSet { defaults.set(enableFallbackResolver, forKey: TikTokVideoResolver.enableFallbackDefaultsKey) }
    }

    var cobaltAPIKey: String {
        didSet { KeychainHelper.save(cobaltAPIKey, account: TikTokVideoResolver.customAPIKeyAccount) }
    }

    private enum Keys {
        static let autoCopyCleanLink = "tikkit.autoCopyCleanLink"
        static let preferHDVideo = "tikkit.preferHDVideo"
        static let smartClipboard = "tikkit.smartClipboard"
        static let autoSaveToVault = "tikkit.autoSaveToVault"
        static let preferOnDeviceSpeech = "tikkit.preferOnDeviceSpeech"
    }

    @ObservationIgnored
    private var toastTask: Task<Void, Never>?
    @ObservationIgnored
    private var activeLoadTask: Task<Void, Never>?
    @ObservationIgnored
    private var lastHandledPasteboardChangeCount: Int = -1

    init(
        historyStore: HistoryStore? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.historyStore = historyStore ?? HistoryStore(defaults: defaults)
        self.defaults = defaults
        self.autoCopyCleanLink = defaults.object(forKey: Keys.autoCopyCleanLink) as? Bool ?? true
        self.preferHDVideo = defaults.object(forKey: Keys.preferHDVideo) as? Bool ?? true
        self.smartClipboardEnabled = defaults.object(forKey: Keys.smartClipboard) as? Bool ?? true
        self.autoSaveToVault = defaults.object(forKey: Keys.autoSaveToVault) as? Bool ?? true
        self.preferOnDeviceSpeech = defaults.object(forKey: Keys.preferOnDeviceSpeech) as? Bool ?? true
        self.customResolverEndpoint = defaults.string(forKey: TikTokVideoResolver.customEndpointDefaultsKey) ?? ""
        self.enableFallbackResolver = defaults.object(forKey: TikTokVideoResolver.enableFallbackDefaultsKey) as? Bool ?? true
        self.cobaltAPIKey = KeychainHelper.read(account: TikTokVideoResolver.customAPIKeyAccount) ?? ""
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.toastMessage = nil
                }
            }
        }
    }

    /// Copies text to pasteboard while suppressing the Smart Clipboard self-detection banner.
    func copyTextToPasteboard(_ text: String, toast: String) {
        UIPasteboard.general.string = text
        lastHandledPasteboardChangeCount = UIPasteboard.general.changeCount
        detectedClipboardURLBanner = false
        showToast(toast)
    }

    func markPasteboardHandled() {
        lastHandledPasteboardChangeCount = UIPasteboard.general.changeCount
        detectedClipboardURLBanner = false
    }

    func cancelActiveLoad() {
        activeLoadTask?.cancel()
        activeLoadTask = nil
        isBusy = false
        busyMessage = ""
        downloadProgress = nil
        showToast("Đã huỷ tác vụ đang chạy")
    }

    /// Detects probable URLs in clipboard without triggering iOS paste permission alert.
    func checkClipboardForSmartBanner() {
        guard smartClipboardEnabled else {
            detectedClipboardURLBanner = false
            return
        }

        let count = UIPasteboard.general.changeCount
        guard count != lastHandledPasteboardChangeCount else { return }

        UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                guard self.smartClipboardEnabled else {
                    self.detectedClipboardURLBanner = false
                    return
                }
                if case .success(let patterns) = result, patterns.contains(.probableWebURL) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        self.detectedClipboardURLBanner = true
                    }
                } else {
                    self.detectedClipboardURLBanner = false
                }
            }
        }
    }

    func dismissClipboardBanner() {
        lastHandledPasteboardChangeCount = UIPasteboard.general.changeCount
        withAnimation(.easeOut(duration: 0.2)) {
            detectedClipboardURLBanner = false
        }
    }

    func handleIncomingDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "tikkit" else { return }
        let host = url.host?.lowercased() ?? ""

        if host == "pick-photo" {
            selectedTab = .home
            shouldOpenPhotoPicker = true
            return
        }

        if host == "import-image" {
            markPasteboardHandled()
            let pngData = UIPasteboard.general.data(forPasteboardType: UTType.png.identifier)
            if let image = pngData.flatMap({ UIImage(data: $0) }) ?? UIPasteboard.general.image {
                setDirectStickerImage(image, label: "Ảnh vừa chia sẻ")
                showToast("Đã nạp ảnh từ Share Extension vào Sticker AI!")
            } else {
                errorMessage = "Không tìm thấy ảnh vừa chia sẻ trong Clipboard."
            }
            return
        }

        if host == "import",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let rawTarget = components.queryItems?.first(where: { $0.name == "url" })?.value,
           !rawTarget.isEmpty {
            selectedTab = .home
            inputText = rawTarget
            startCleanAndLoadVideo(rawInput: rawTarget)
        }
    }

    func consumePendingShortcutCommand() {
        guard let command = ShortcutCommandBridge.shared.consume() else { return }
        selectedTab = .home
        switch command {
        case .importURL(let rawURL):
            inputText = rawURL
            startCleanAndLoadVideo(rawInput: rawURL)
        case .pasteAndProcess:
            pasteFromClipboardAndProcess()
        }
    }

    func pasteFromClipboardAndProcess() {
        lastHandledPasteboardChangeCount = UIPasteboard.general.changeCount
        detectedClipboardURLBanner = false

        guard let pasted = UIPasteboard.general.string,
              !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("Clipboard đang trống")
            return
        }
        inputText = pasted
        startCleanAndLoadVideo(rawInput: pasted)
    }

    func startCleanAndLoadVideo(rawInput: String? = nil) {
        activeLoadTask?.cancel()
        activeLoadTask = Task { [weak self] in
            await self?.cleanAndLoadVideo(rawInput: rawInput)
        }
    }

    func cleanOnly(rawInput: String? = nil) async {
        let source = rawInput ?? inputText
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Hãy dán link trước nhé."
            return
        }

        errorMessage = nil
        isBusy = true
        downloadProgress = nil
        busyMessage = "Đang làm sạch link..."
        defer {
            isBusy = false
            busyMessage = ""
        }

        do {
            let cleaned = try await TikTokLinkCleaner.clean(source)
            cleanResult = cleaned
            historyStore.append(cleaned)
            if autoCopyCleanLink {
                copyTextToPasteboard(cleaned.cleanURL, toast: "Đã làm sạch & copy link!")
            } else {
                showToast("Đã làm sạch link!")
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cleanAndLoadVideo(rawInput: String? = nil) async {
        let source = rawInput ?? inputText
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Hãy dán link trước nhé."
            return
        }

        errorMessage = nil
        isBusy = true
        downloadProgress = nil
        busyMessage = "Đang làm sạch link..."

        do {
            let cleaned = try await TikTokLinkCleaner.clean(source)
            try Task.checkCancellation()
            cleanResult = cleaned
            historyStore.append(cleaned)

            if autoCopyCleanLink {
                UIPasteboard.general.string = cleaned.cleanURL
                lastHandledPasteboardChangeCount = UIPasteboard.general.changeCount
                detectedClipboardURLBanner = false
            }

            guard let urlObj = URL(string: cleaned.cleanURL),
                  TikTokLinkCleaner.supportsMediaDownload(urlObj) else {
                isBusy = false
                busyMessage = ""
                showToast("Đã làm sạch link \(cleaned.platform.displayName)!")
                return
            }

            let isTikTok = TikTokLinkCleaner.isTikTokURL(urlObj)
            let hasCustomEndpoint = !customResolverEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !isTikTok && !hasCustomEndpoint {
                isBusy = false
                busyMessage = ""
                showToast("Đã làm sạch link \(cleaned.platform.displayName)!")
                errorMessage = VideoResolverError.requiresCustomResolver(cleaned.platform.displayName).errorDescription
                return
            }

            busyMessage = "Đang lấy nội dung \(cleaned.platform.displayName)..."
            let resolved = try await TikTokVideoResolver.resolveMedia(
                from: cleaned.cleanURL,
                preferHD: preferHDVideo
            )
            try Task.checkCancellation()

            if resolved.isPhotoSlideshow {
                videoURL = nil
                videoDuration = 0
                stickerSourceImage = nil
                stickerSourceLabel = ""
                slideImageURLs = resolved.imageURLs
                videoTitle = resolved.title
                videoAuthor = resolved.authorName
                musicDownloadURL = resolved.musicDownloadURL
                musicTitle = resolved.musicTitle ?? ""
                musicAuthor = resolved.musicAuthor ?? ""
                exportedAudio = nil

                isBusy = false
                busyMessage = ""
                downloadProgress = nil
                showToast("Đã tìm thấy \(resolved.imageURLs.count) ảnh slide!")
                return
            }

            busyMessage = "Đang tải video về máy..."
            downloadProgress = 0
            let localURL = try await TikTokVideoResolver.downloadVideo(from: resolved) { [weak self] progress in
                Task { @MainActor in
                    self?.downloadProgress = progress
                    let pct = Int(progress * 100)
                    self?.busyMessage = "Đang tải video... \(pct)%"
                }
            }
            try Task.checkCancellation()
            await loadLocalVideo(
                url: localURL,
                title: resolved.title,
                author: resolved.authorName,
                musicURL: resolved.musicDownloadURL,
                musicTitle: resolved.musicTitle ?? "",
                musicAuthor: resolved.musicAuthor ?? ""
            )

            isBusy = false
            busyMessage = ""
            downloadProgress = nil
            activeLoadTask = nil
            showToast(autoCopyCleanLink ? "Đã copy link sạch & tải xong video!" : "Tải xong video!")
        } catch is CancellationError {
            isBusy = false
            busyMessage = ""
            downloadProgress = nil
            activeLoadTask = nil
        } catch {
            isBusy = false
            busyMessage = ""
            downloadProgress = nil
            activeLoadTask = nil
            errorMessage = error.localizedDescription
        }
    }

    func loadLocalVideo(
        url: URL,
        title: String = "Video từ Thư viện",
        author: String = "Photos",
        musicURL: URL? = nil,
        musicTitle: String = "",
        musicAuthor: String = ""
    ) async {
        errorMessage = nil
        exportedAudio = nil
        slideImageURLs = []
        stickerSourceImage = nil
        stickerSourceLabel = ""

        let asset = AVURLAsset(url: url)
        do {
            let durationCM = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(durationCM)
            videoDuration = (seconds.isFinite && seconds > 0) ? seconds : 0
            videoTitle = title
            videoAuthor = author
            musicDownloadURL = musicURL
            self.musicTitle = musicTitle
            self.musicAuthor = musicAuthor
            videoURL = url
        } catch {
            errorMessage = "Không thể đọc thời lượng video: \(error.localizedDescription)"
        }
    }

    func setDirectStickerImage(_ image: UIImage, label: String) {
        stickerSourceImage = image
        stickerSourceLabel = label
        selectedTab = .sticker
    }

    func clearDirectStickerImage() {
        stickerSourceImage = nil
        stickerSourceLabel = ""
    }

    func saveSingleSlideToPhotos(url: URL, index: Int) async {
        errorMessage = nil
        do {
            let tempURL = try await TikTokVideoResolver.downloadImageToTemp(from: url, index: index)
            defer { try? FileManager.default.removeItem(at: tempURL) }
            try await MediaExportHelper.saveFileToPhotos(tempURL, isVideo: false)
            showToast("Đã lưu ảnh #\(index + 1) vào Thư viện ảnh!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveAllSlidesToPhotos() async {
        guard !slideImageURLs.isEmpty else { return }
        errorMessage = nil
        isSavingSlides = true
        slideSaveProgress = 0
        defer {
            isSavingSlides = false
            slideSaveProgress = 0
        }

        let total = slideImageURLs.count
        var savedCount = 0

        for (index, url) in slideImageURLs.enumerated() {
            do {
                let tempURL = try await TikTokVideoResolver.downloadImageToTemp(from: url, index: index)
                defer { try? FileManager.default.removeItem(at: tempURL) }
                try await MediaExportHelper.saveFileToPhotos(tempURL, isVideo: false)
                savedCount += 1
            } catch {
                errorMessage = "Lỗi lưu ảnh #\(index + 1): \(error.localizedDescription)"
            }
            slideSaveProgress = Double(index + 1) / Double(total)
        }

        if savedCount > 0 {
            showToast("Đã lưu \(savedCount)/\(total) ảnh slide vào Ảnh!")
        }
    }

    func sendSlideToStickerStudio(url: URL, index: Int) async {
        errorMessage = nil
        isBusy = true
        busyMessage = "Đang tải ảnh slide #\(index + 1)..."
        defer {
            isBusy = false
            busyMessage = ""
        }

        do {
            let data = try await TikTokVideoResolver.downloadImageData(from: url)
            guard let image = UIImage(data: data) else {
                errorMessage = "Không thể đọc dữ liệu ảnh slide này."
                return
            }
            setDirectStickerImage(image, label: "Ảnh Slide #\(index + 1)")
            showToast("Đã nạp ảnh vào Sticker AI!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func copyCleanLink() {
        guard let clean = cleanResult?.cleanURL else { return }
        copyTextToPasteboard(clean, toast: "Đã copy link sạch!")
    }

    func saveLoadedVideoToPhotos() async {
        guard let url = videoURL else { return }
        do {
            try await MediaExportHelper.saveFileToPhotos(url, isVideo: true)
            showToast("Đã lưu video MP4 vào Ảnh!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func prepareAudioDownload(vaultStore: VaultStore? = nil) async {
        guard videoURL != nil || musicDownloadURL != nil else {
            errorMessage = "Chưa có video hoặc link để tải MP3."
            return
        }

        errorMessage = nil
        isExportingAudio = true
        defer { isExportingAudio = false }

        let suggested = !musicTitle.isEmpty
            ? musicTitle
            : (!videoTitle.isEmpty ? videoTitle : "TikKit_Audio")

        do {
            let result = try await AudioExportService.exportAudio(
                remoteMusicURL: musicDownloadURL,
                localVideoURL: videoURL,
                suggestedTitle: suggested
            )
            exportedAudio = result

            if autoSaveToVault, let vaultStore {
                vaultStore.saveFile(
                    from: result.fileURL,
                    kind: .audio,
                    title: result.displayTitle,
                    subtitle: "\(result.formatLabel) • \(musicAuthor.isEmpty ? videoAuthor : musicAuthor)",
                    preferredExtension: result.formatLabel.lowercased()
                )
            }

            showToast("Sẵn sàng tải \(result.formatLabel) (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearTemporaryCache() {
        activeLoadTask?.cancel()
        activeLoadTask = nil
        let tmp = FileManager.default.temporaryDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for file in files {
                let name = file.lastPathComponent
                if name.hasPrefix("tikkit_") || name.hasSuffix(".mp3") || name.hasSuffix(".m4a") {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
        // Clear references to deleted temp media so GIF/Sticker studios don't read missing files.
        videoURL = nil
        videoDuration = 0
        videoTitle = ""
        videoAuthor = ""
        musicDownloadURL = nil
        musicTitle = ""
        musicAuthor = ""
        exportedAudio = nil
        slideImageURLs = []
        downloadProgress = nil
        ThumbnailCache.shared.clearAll()
        showToast("Đã dọn bộ nhớ tạm")
    }
}
