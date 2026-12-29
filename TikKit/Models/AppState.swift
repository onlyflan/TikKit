import AVFoundation
import Foundation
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
    case history
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .home

    @Published var inputText: String = ""
    @Published var cleanResult: CleanLinkResult?
    @Published var history: [CleanLinkResult] = []

    @Published var videoURL: URL?
    @Published var videoDuration: Double = 0
    @Published var videoTitle: String = ""
    @Published var videoAuthor: String = ""

    @Published var musicDownloadURL: URL?
    @Published var musicTitle: String = ""
    @Published var musicAuthor: String = ""
    @Published var exportedAudio: ExportedAudioResult?
    @Published var isExportingAudio: Bool = false

    @Published var isBusy: Bool = false
    @Published var busyMessage: String = ""
    @Published var errorMessage: String?
    @Published var toastMessage: String?

    @Published var shouldOpenPhotoPicker: Bool = false

    @AppStorage("tikkit.autoCopyCleanLink") var autoCopyCleanLink: Bool = true
    @AppStorage("tikkit.preferHDVideo") var preferHDVideo: Bool = true
    @AppStorage(TikTokVideoResolver.customEndpointDefaultsKey) var customResolverEndpoint: String = ""

    private let historyKey = "tikkit.cleanLinkHistory.v1"
    private var toastTask: Task<Void, Never>?

    init() {
        loadHistory()
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.toastMessage = nil
                }
            }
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

        if host == "import",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let rawTarget = components.queryItems?.first(where: { $0.name == "url" })?.value,
           !rawTarget.isEmpty {
            selectedTab = .home
            inputText = rawTarget
            Task {
                await cleanAndLoadVideo(rawInput: rawTarget)
            }
        }
    }

    func pasteFromClipboardAndProcess() {
        guard let pasted = UIPasteboard.general.string,
              !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showToast("Clipboard đang trống")
            return
        }
        inputText = pasted
        Task {
            await cleanAndLoadVideo(rawInput: pasted)
        }
    }

    func cleanOnly(rawInput: String? = nil) async {
        let source = rawInput ?? inputText
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Hãy dán link TikTok trước nhé."
            return
        }

        errorMessage = nil
        isBusy = true
        busyMessage = "Đang làm sạch link..."
        defer {
            isBusy = false
            busyMessage = ""
        }

        do {
            let cleaned = try await TikTokLinkCleaner.clean(source)
            cleanResult = cleaned
            appendHistory(cleaned)
            if autoCopyCleanLink {
                UIPasteboard.general.string = cleaned.cleanURL
                showToast("Đã làm sạch & copy link!")
            } else {
                showToast("Đã làm sạch link!")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cleanAndLoadVideo(rawInput: String? = nil) async {
        let source = rawInput ?? inputText
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Hãy dán link TikTok trước nhé."
            return
        }

        errorMessage = nil
        isBusy = true
        busyMessage = "Đang làm sạch link..."

        do {
            let cleaned = try await TikTokLinkCleaner.clean(source)
            cleanResult = cleaned
            appendHistory(cleaned)

            if autoCopyCleanLink {
                UIPasteboard.general.string = cleaned.cleanURL
            }

            guard let urlObj = URL(string: cleaned.cleanURL), TikTokLinkCleaner.isTikTokURL(urlObj) else {
                isBusy = false
                busyMessage = ""
                showToast("Đã làm sạch link!")
                return
            }

            busyMessage = "Đang lấy luồng video & nhạc..."
            let resolved = try await TikTokVideoResolver.resolveMedia(
                from: cleaned.cleanURL,
                preferHD: preferHDVideo
            )

            busyMessage = "Đang tải video về máy..."
            let localURL = try await TikTokVideoResolver.downloadVideo(from: resolved)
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
            showToast(autoCopyCleanLink ? "Đã copy link sạch & tải xong video!" : "Tải xong video!")
        } catch {
            isBusy = false
            busyMessage = ""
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

    func copyCleanLink() {
        guard let clean = cleanResult?.cleanURL else { return }
        UIPasteboard.general.string = clean
        showToast("Đã copy link sạch!")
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

    func prepareAudioDownload() async {
        guard videoURL != nil || musicDownloadURL != nil else {
            errorMessage = "Chưa có video hoặc link TikTok để tải MP3."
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
            showToast("Sẵn sàng tải \(result.formatLabel) (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearHistory() {
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    func clearTemporaryCache() {
        let tmp = FileManager.default.temporaryDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for file in files {
                let name = file.lastPathComponent
                if name.hasPrefix("tikkit_") || name.hasSuffix(".mp3") || name.hasSuffix(".m4a") {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
        exportedAudio = nil
        showToast("Đã dọn bộ nhớ tạm")
    }

    private func appendHistory(_ item: CleanLinkResult) {
        history.removeAll { $0.cleanURL == item.cleanURL }
        history.insert(item, at: 0)
        if history.count > 30 {
            history = Array(history.prefix(30))
        }
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: historyKey)
        }
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([CleanLinkResult].self, from: data) else {
            return
        }
        history = decoded
    }
}
