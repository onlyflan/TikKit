import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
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
                    onPickPhoto: { showingPhotoPicker = true }
                )
                .tabItem {
                    Label("Sticker AI", systemImage: "person.and.background.dotted")
                }
                .tag(AppTab.sticker)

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
        .sheet(isPresented: $showingSettings) {
            SettingsSheetView()
                .environmentObject(appState)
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
}

// MARK: - Tab 1: Link & Tải (MP4 / MP3 / Link Sạch)

private struct HomeImportTabView: View {
    @EnvironmentObject private var appState: AppState
    let onPickPhoto: () -> Void
    let onOpenSettings: () -> Void

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    inputCard

                    if let error = appState.errorMessage {
                        errorBanner(error)
                    }

                    if let clean = appState.cleanResult {
                        cleanLinkCard(clean)
                    }

                    if appState.videoURL != nil {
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
        }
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
                TextField("Dán link vt.tiktok.com / tiktok.com...", text: $appState.inputText)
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
                    Task { await appState.prepareAudioDownload() }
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
            Label("Cách dùng siêu nhanh từ TikTok", systemImage: "bolt.fill")
                .font(.headline)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 6) {
                Text("1. Trong app TikTok, bấm **Chia sẻ (Share)** → **Thêm (...)** → chọn **TikKit**.")
                Text("2. Bấm **Copy Link Sạch** ngay, hoặc mở **TikKit** để tải **MP4 / MP3**.")
                Text("3. Chuyển sang tab **Tạo GIF** hoặc **Sticker AI** ở thanh bên dưới để cắt GIF và tách nền gửi thẳng qua **Messenger / Zalo / iMessage**.")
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
                        subtitle: "Tải video từ link TikTok hoặc chọn 1 video trong Thư viện ảnh để bắt đầu cắt GIF gửi Messenger.",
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

                            StickerStudioView(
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
                        icon: "person.and.background.dotted",
                        title: "Chưa có video để tạo Sticker AI",
                        subtitle: "Nạp video TikTok hoặc chọn từ Thư viện ảnh, chọn đúng 1 khoảnh khắc rồi để AI trên iPhone tự tách nền.",
                        onPasteLink: {
                            appState.selectedTab = .home
                            appState.pasteFromClipboardAndProcess()
                        },
                        onPickPhoto: onPickPhoto
                    )
                }
            }
            .navigationTitle("Sticker AI")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Tab 4: Lịch sử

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

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Video đang chỉnh sửa" : title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(author) • \(String(format: "%.1fs", duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                onChangeVideo()
            } label: {
                Label("Đổi video", systemImage: "photo.on.rectangle")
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
                    Label("Chọn video từ Thư viện ảnh", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
        .padding(16)
    }
}

private struct SettingsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Hành vi mặc định") {
                    Toggle("Tự động copy link sạch vào Clipboard", isOn: $appState.autoCopyCleanLink)
                    Toggle("Ưu tiên tải video chất lượng HD", isOn: $appState.preferHDVideo)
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

                Section("Bộ nhớ tạm") {
                    Button("Dọn file video / GIF / MP3 tạm", role: .destructive) {
                        appState.clearTemporaryCache()
                    }
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: "1.1.0")
                    LabeledContent("Tách nền AI", value: "Apple Vision (On-Device)")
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
