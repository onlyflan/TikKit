import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vaultStore: VaultStore

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var selectedStickerImageItem: PhotosPickerItem?
    @State private var showingStickerImagePicker = false
    @State private var showingSettings = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $appState.selectedTab) {
                HomeImportTabView(
                    onPickPhoto: { showingPhotoPicker = true },
                    onOpenSettings: { showingSettings = true }
                )
                .tabItem {
                    Label("Link & Tải", systemImage: "arrow.down.circle.fill")
                }
                .tag(AppTab.home)

                GIFTabView(
                    onPickPhoto: { showingPhotoPicker = true }
                )
                .tabItem {
                    Label("Tạo GIF", systemImage: "sparkles.rectangle.stack.fill")
                }
                .tag(AppTab.gif)

                StickerTabView(
                    onPickVideo: { showingPhotoPicker = true },
                    onPickImage: { showingStickerImagePicker = true }
                )
                .tabItem {
                    Label("Sticker AI", systemImage: "person.and.background.dotted")
                }
                .tag(AppTab.sticker)

                VaultTabView(
                    onOpenSettings: { showingSettings = true }
                )
                .tabItem {
                    Label("Kho Meme", systemImage: "tray.full.fill")
                }
                .tag(AppTab.vault)

                HistoryTabView(
                    onOpenSettings: { showingSettings = true }
                )
                .tabItem {
                    Label("Lịch sử", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)
            }

            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.88), in: Capsule())
                    .shadow(radius: 8)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .photosPicker(
            isPresented: $showingPhotoPicker,
            selection: $selectedPhotoItem,
            matching: .videos
        )
        .photosPicker(
            isPresented: $showingStickerImagePicker,
            selection: $selectedStickerImageItem,
            matching: .images
        )
        .onChange(of: appState.shouldOpenPhotoPicker) { _, shouldOpen in
            if shouldOpen {
                showingPhotoPicker = true
                appState.shouldOpenPhotoPicker = false
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task { await handlePickedPhotoItem(newItem) }
        }
        .onChange(of: selectedStickerImageItem) { _, newItem in
            guard let newItem else { return }
            Task { await handlePickedStickerImageItem(newItem) }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheetView()
                .environmentObject(appState)
                .environmentObject(vaultStore)
        }
    }

    private func handlePickedPhotoItem(_ item: PhotosPickerItem) async {
        appState.isBusy = true
        appState.busyMessage = "Đang nạp video từ Ảnh..."
        defer {
            appState.isBusy = false
            appState.busyMessage = ""
            selectedPhotoItem = nil
        }

        do {
            if let movie = try await item.loadTransferable(type: VideoMovieTransferable.self) {
                await appState.loadLocalVideo(url: movie.url)
                appState.showToast("Đã nạp video từ Thư viện ảnh!")
            } else {
                appState.errorMessage = "Không thể đọc file video đã chọn."
            }
        } catch {
            appState.errorMessage = "Lỗi chọn video: \(error.localizedDescription)"
        }
    }

    private func handlePickedStickerImageItem(_ item: PhotosPickerItem) async {
        defer { selectedStickerImageItem = nil }
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                appState.setDirectStickerImage(image, label: "Ảnh từ Thư viện")
                appState.showToast("Đã nạp ảnh vào Sticker AI!")
            } else {
                appState.errorMessage = "Không thể đọc ảnh đã chọn."
            }
        } catch {
            appState.errorMessage = "Lỗi chọn ảnh: \(error.localizedDescription)"
        }
    }
}

// MARK: - Tab 1: Link & Tải (MP4 / MP3 / Slide ảnh / AI Tools)

private struct HomeImportTabView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vaultStore: VaultStore
    let onPickPhoto: () -> Void
    let onOpenSettings: () -> Void

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false
    @State private var showingAudioTrimmer = false
    @State private var trimmerSourceURL: URL?
    @State private var showingTranscriptSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if appState.detectedClipboardURLBanner {
                        smartClipboardBanner
                    }

                    inputCard

                    if let error = appState.errorMessage {
                        errorBanner(error)
                    }

                    if let clean = appState.cleanResult {
                        cleanLinkCard(clean)
                    }

                    if !appState.slideImageURLs.isEmpty {
                        SlideGalleryCard()
                    } else if appState.videoURL != nil {
                        mediaReadyCard
                    } else {
                        quickGuideCard
                    }

                    if let audio = appState.exportedAudio {
                        AudioPreviewCard(
                            audio: audio,
                            author: appState.musicAuthor.isEmpty ? appState.videoAuthor : appState.musicAuthor,
                            onShare: {
                                shareItems = [audio.fileURL]
                                showingShareSheet = true
                            },
                            onTrim: {
                                trimmerSourceURL = audio.fileURL
                                showingAudioTrimmer = true
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .navigationTitle("TikKit")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onOpenSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Cài đặt")
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: shareItems)
            }
            .sheet(isPresented: $showingAudioTrimmer) {
                if let url = trimmerSourceURL ?? appState.exportedAudio?.fileURL ?? appState.videoURL {
                    AudioTrimmerSheet(
                        sourceURL: url,
                        title: appState.musicTitle.isEmpty ? appState.videoTitle : appState.musicTitle,
                        author: appState.musicAuthor.isEmpty ? appState.videoAuthor : appState.musicAuthor,
                        autoSaveToVault: appState.autoSaveToVault,
                        onToast: { appState.showToast($0) }
                    )
                    .environmentObject(vaultStore)
                }
            }
            .sheet(isPresented: $showingTranscriptSheet) {
                if let url = appState.videoURL ?? appState.exportedAudio?.fileURL {
                    TranscriptSheet(
                        mediaURL: url,
                        title: appState.videoTitle,
                        preferOnDevice: appState.preferOnDeviceSpeech,
                        onToast: { appState.showToast($0) }
                    )
                }
            }
        }
    }

    private var smartClipboardBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "link.circle.fill")
                .font(.title2)
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 2) {
                Text("Phát hiện link vừa copy!")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Chạm để dán & xử lý ngay lập tức")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.9))
            }

            Spacer()

            Button("Xử lý") {
                appState.pasteFromClipboardAndProcess()
            }
            .font(.caption.bold())
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(Color.accentColor)
            .controlSize(.small)

            Button {
                appState.dismissClipboardBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.9))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            LinearGradient(
                colors: [Color.accentColor, Color.accentColor.opacity(0.78)],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Link TikTok hoặc Video", systemImage: "link.badge.plus")
                    .font(.headline)
                Spacer()
                Button {
                    appState.pasteFromClipboardAndProcess()
                } label: {
                    Label("Dán nhanh", systemImage: "doc.on.clipboard")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.isBusy)
            }

            HStack(spacing: 8) {
                TextField("Dán link video hoặc slide /photo/...", text: $appState.inputText)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        Task { await appState.cleanAndLoadVideo() }
                    }

                if !appState.inputText.isEmpty {
                    Button {
                        appState.inputText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task { await appState.cleanAndLoadVideo() }
                } label: {
                    HStack {
                        if appState.isBusy {
                            ProgressView()
                                .tint(.white)
                            Text(appState.busyMessage.isEmpty ? "Đang xử lý..." : appState.busyMessage)
                                .lineLimit(1)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Làm sạch & Tải")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isBusy)

                Button {
                    Task { await appState.cleanOnly() }
                } label: {
                    Text("Chỉ lọc link")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .disabled(appState.isBusy)
            }

            Divider()

            Button {
                onPickPhoto()
            } label: {
                Label("Chọn video có sẵn trong Thư viện ảnh", systemImage: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .disabled(appState.isBusy)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                appState.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func cleanLinkCard(_ result: CleanLinkResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Link sạch (đã bỏ tracking)", systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                Spacer()
                if result.removedParamsCount > 0 {
                    Text("-\(result.removedParamsCount) tham số")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            Text(result.cleanURL)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 10) {
                Button {
                    appState.copyCleanLink()
                } label: {
                    Label("Copy Link Sạch", systemImage: "doc.on.doc.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    if let url = URL(string: result.cleanURL) {
                        shareItems = [url]
                    } else {
                        shareItems = [result.cleanURL]
                    }
                    showingShareSheet = true
                } label: {
                    Label("Gửi link", systemImage: "paperplane.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var mediaReadyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.videoTitle.isEmpty ? "Video đã sẵn sàng" : appState.videoTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("\(appState.videoAuthor) • \(String(format: "%.1fs", appState.videoDuration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !appState.musicTitle.isEmpty {
                        Label(appState.musicTitle, systemImage: "music.note")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            // Primary download actions: MP4 & MP3
            HStack(spacing: 10) {
                Button {
                    Task { await appState.saveLoadedVideoToPhotos() }
                } label: {
                    Label("Tải MP4", systemImage: "film.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task { await appState.prepareAudioDownload(vaultStore: vaultStore) }
                } label: {
                    HStack(spacing: 6) {
                        if appState.isExportingAudio {
                            ProgressView()
                        } else {
                            Image(systemName: "music.note")
                        }
                        Text(appState.musicDownloadURL != nil ? "Tải MP3" : "Tách âm thanh")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .disabled(appState.isExportingAudio)
            }

            // Extra tools: Ringtone trimmer & Speech-to-Text
            HStack(spacing: 10) {
                Button {
                    trimmerSourceURL = appState.exportedAudio?.fileURL ?? appState.videoURL
                    showingAudioTrimmer = true
                } label: {
                    Label("Cắt MP3 / Chuông", systemImage: "scissors")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)

                Button {
                    showingTranscriptSheet = true
                } label: {
                    Label("Tách lời thoại AI", systemImage: "waveform.and.mic")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }

            Divider()

            // Quick jump to dedicated studio tabs
            HStack(spacing: 10) {
                Button {
                    appState.selectedTab = .gif
                } label: {
                    Label("Mở Tạo GIF", systemImage: "sparkles.rectangle.stack")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)

                Button {
                    appState.selectedTab = .sticker
                } label: {
                    Label("Mở Sticker AI", systemImage: "person.and.background.dotted")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var quickGuideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Tính năng mới trên TikKit v1.2", systemImage: "bolt.fill")
                .font(.headline)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 6) {
                Text("1. **Smart Clipboard:** Copy link TikTok rồi mở app là có banner 1 chạm xử lý.")
                Text("2. **Slide ảnh `/photo/`:** Tải hàng loạt ảnh gốc không watermark & nhạc MP3.")
                Text("3. **Sticker động không nền:** Bật tách nền AI từng frame ngay trong tab **Tạo GIF**.")
                Text("4. **Kho Meme:** Lưu sẵn GIF/Sticker/MP3 để bấm 1 chạm Copy gửi Messenger.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Tab 2: Tạo GIF

private struct GIFTabView: View {
    @EnvironmentObject private var appState: AppState
    let onPickPhoto: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let videoURL = appState.videoURL {
                    ScrollView {
                        VStack(spacing: 14) {
                            ActiveVideoHeaderBar(
                                title: appState.videoTitle,
                                author: appState.videoAuthor,
                                duration: appState.videoDuration,
                                onChangeVideo: onPickPhoto
                            )

                            GIFStudioView(
                                videoURL: videoURL,
                                duration: appState.videoDuration,
                                onToast: { appState.showToast($0) },
                                onError: { appState.errorMessage = $0 }
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                } else {
                    EmptyStudioPlaceholder(
                        icon: "sparkles.rectangle.stack",
                        title: "Chưa có video để tạo GIF",
                        subtitle: "Tải video từ link TikTok hoặc chọn 1 video trong Thư viện ảnh để cắt GIF hoặc Sticker động không nền.",
                        onPasteLink: {
                            appState.selectedTab = .home
                            appState.pasteFromClipboardAndProcess()
                        },
                        onPickPhoto: onPickPhoto
                    )
                }
            }
            .navigationTitle("Tạo GIF")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Tab 3: Sticker AI

private struct StickerTabView: View {
    @EnvironmentObject private var appState: AppState
    let onPickVideo: () -> Void
    let onPickImage: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if appState.stickerSourceImage != nil || appState.videoURL != nil {
                    ScrollView {
                        VStack(spacing: 14) {
                            if let directImage = appState.stickerSourceImage {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(appState.stickerSourceLabel.isEmpty ? "Ảnh đang chọn" : appState.stickerSourceLabel)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text("Chế độ tách nền trực tiếp từ ảnh")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if appState.videoURL != nil {
                                        Button("Dùng video") {
                                            appState.clearDirectStickerImage()
                                        }
                                        .font(.caption.bold())
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    Button {
                                        onPickImage()
                                    } label: {
                                        Label("Đổi ảnh", systemImage: "photo")
                                            .font(.caption.bold())
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                                StickerStudioView(
                                    videoURL: appState.videoURL,
                                    duration: appState.videoDuration,
                                    directImage: directImage,
                                    onToast: { appState.showToast($0) },
                                    onError: { appState.errorMessage = $0 }
                                )
                            } else if let videoURL = appState.videoURL {
                                ActiveVideoHeaderBar(
                                    title: appState.videoTitle,
                                    author: appState.videoAuthor,
                                    duration: appState.videoDuration,
                                    onChangeVideo: onPickVideo,
                                    onPickImage: onPickImage
                                )

                                StickerStudioView(
                                    videoURL: videoURL,
                                    duration: appState.videoDuration,
                                    directImage: nil,
                                    onToast: { appState.showToast($0) },
                                    onError: { appState.errorMessage = $0 }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                } else {
                    EmptyStudioPlaceholder(
                        icon: "person.and.background.dotted",
                        title: "Chưa có video hoặc ảnh",
                        subtitle: "Nạp video TikTok, chọn video hoặc chọn thẳng 1 ảnh từ Thư viện ảnh để tách nền AI tạo Sticker.",
                        onPasteLink: {
                            appState.selectedTab = .home
                            appState.pasteFromClipboardAndProcess()
                        },
                        onPickPhoto: onPickVideo,
                        onPickImage: onPickImage
                    )
                }
            }
            .navigationTitle("Sticker AI")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Tab 5: Lịch sử

private struct HistoryTabView: View {
    @EnvironmentObject private var appState: AppState
    let onOpenSettings: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if appState.history.isEmpty {
                    ContentUnavailableView(
                        "Chưa có lịch sử",
                        systemImage: "clock",
                        description: Text("Các link TikTok bạn làm sạch sẽ xuất hiện tại đây để copy hoặc tải lại bất cứ lúc nào.")
                    )
                } else {
                    List {
                        ForEach(appState.history) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.cleanURL)
                                    .font(.footnote.monospaced())
                                    .lineLimit(2)

                                HStack {
                                    Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Copy") {
                                        UIPasteboard.general.string = item.cleanURL
                                        appState.showToast("Đã copy link sạch!")
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button("Tải lại") {
                                        appState.inputText = item.cleanURL
                                        appState.selectedTab = .home
                                        Task { await appState.cleanAndLoadVideo(rawInput: item.cleanURL) }
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            appState.deleteHistoryItems(at: offsets)
                        }
                    }
                }
            }
            .navigationTitle("Lịch sử link")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !appState.history.isEmpty {
                        Button("Xoá hết", role: .destructive) {
                            appState.clearHistory()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onOpenSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Cài đặt")
                }
            }
        }
    }
}

// MARK: - Shared Tab Components

private struct ActiveVideoHeaderBar: View {
    let title: String
    let author: String
    let duration: Double
    let onChangeVideo: () -> Void
    var onPickImage: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Video đang chỉnh sửa" : title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(author) • \(String(format: "%.1fs", duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let onPickImage {
                Button {
                    onPickImage()
                } label: {
                    Image(systemName: "photo")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Chọn ảnh làm Sticker")
            }
            Button {
                onChangeVideo()
            } label: {
                Label("Đổi video", systemImage: "film")
                    .font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct EmptyStudioPlaceholder: View {
    let icon: String
    let title: String
    let subtitle: String
    let onPasteLink: () -> Void
    let onPickPhoto: () -> Void
    var onPickImage: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 52))
                .foregroundStyle(.tint)

            VStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            VStack(spacing: 10) {
                Button {
                    onPasteLink()
                } label: {
                    Label("Dán link TikTok từ Clipboard", systemImage: "doc.on.clipboard.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onPickPhoto()
                } label: {
                    Label("Chọn video từ Thư viện ảnh", systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)

                if let onPickImage {
                    Button {
                        onPickImage()
                    } label: {
                        Label("Chọn ảnh làm Sticker AI", systemImage: "photo.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: 260)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .padding(16)
    }
}

private struct SettingsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vaultStore: VaultStore
    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Hành vi mặc định") {
                    Toggle("Tự phát hiện link vừa copy (Smart Clipboard)", isOn: $appState.smartClipboardEnabled)
                    Toggle("Tự động copy link sạch vào Clipboard", isOn: $appState.autoCopyCleanLink)
                    Toggle("Ưu tiên tải video chất lượng HD", isOn: $appState.preferHDVideo)
                    Toggle("Tự lưu GIF / Sticker / MP3 vào Kho Meme", isOn: $appState.autoSaveToVault)
                    Toggle("Ưu tiên nhận diện giọng nói offline", isOn: $appState.preferOnDeviceSpeech)
                }

                Section {
                    TextField(
                        "Mặc định: \(TikTokVideoResolver.defaultEndpoint)",
                        text: $appState.customResolverEndpoint
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                } header: {
                    Text("API phân giải video (Tuỳ chọn)")
                } footer: {
                    Text("Để trống sẽ dùng TikWM API công khai. Bạn có thể nhập URL Cobalt tự host (VD: https://your-cobalt.example.com/) nếu muốn.")
                }

                Section("Lưu trữ & Bộ nhớ") {
                    LabeledContent("Kho Meme", value: "\(vaultStore.items.count) mục • \(MediaExportHelper.formatByteCount(vaultStore.totalSizeBytes))")
                    Button("Dọn toàn bộ Kho Meme", role: .destructive) {
                        vaultStore.clearAll()
                        appState.showToast("Đã dọn sạch Kho Meme")
                    }
                    Button("Dọn file video / GIF / MP3 tạm", role: .destructive) {
                        appState.clearTemporaryCache()
                    }
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: appVersion)
                    LabeledContent("Tách nền AI", value: "Apple Vision (On-Device)")
                    LabeledContent("Tách lời thoại", value: "Apple Speech")
                    LabeledContent("Chế độ cài", value: "Personal Sideload (2 App IDs)")
                }
            }
            .navigationTitle("Cài đặt")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
}
