import SwiftUI

struct HomeImportTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore
    let onPickPhoto: () -> Void
    let onOpenSettings: () -> Void

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false
    @State private var showingAudioTrimmer = false
    @State private var trimmerSourceURL: URL?
    @State private var showingTranscriptSheet = false
    @State private var showingVideoEditor = false

    var body: some View {
        @Bindable var appState = appState

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if appState.detectedClipboardURLBanner {
                        smartClipboardBanner
                    }

                    inputCard(inputText: $appState.inputText)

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
                }
            }
            .sheet(isPresented: $showingTranscriptSheet) {
                if let url = appState.videoURL ?? appState.exportedAudio?.fileURL {
                    TranscriptSheet(
                        mediaURL: url,
                        title: appState.videoTitle,
                        preferOnDevice: appState.preferOnDeviceSpeech,
                        onToast: { appState.showToast($0) },
                        onCopyText: { appState.copyTextToPasteboard($0, toast: "Đã copy lời thoại!") }
                    )
                }
            }
            .sheet(isPresented: $showingVideoEditor) {
                if let url = appState.videoURL {
                    VideoEditorSheet(
                        videoURL: url,
                        duration: appState.videoDuration,
                        title: appState.videoTitle,
                        onApplyToStudio: { editedURL in
                            Task {
                                await appState.loadLocalVideo(
                                    url: editedURL,
                                    title: appState.videoTitle.isEmpty ? "Video đã chỉnh sửa" : "\(appState.videoTitle) (Đã sửa)",
                                    author: appState.videoAuthor.isEmpty ? "TikKit" : appState.videoAuthor,
                                    musicURL: appState.musicDownloadURL,
                                    musicTitle: appState.musicTitle,
                                    musicAuthor: appState.musicAuthor
                                )
                                appState.showToast("Đã nạp video đã chỉnh sửa vào Studio!")
                            }
                        },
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

    private func inputCard(inputText: Binding<String>) -> some View {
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
                TextField("Dán link TikTok, IG, YouTube, X, Threads...", text: inputText)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        appState.startCleanAndLoadVideo()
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
                    appState.startCleanAndLoadVideo()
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

                if appState.isBusy {
                    Button("Huỷ", role: .destructive) {
                        appState.cancelActiveLoad()
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task { await appState.cleanOnly() }
                    } label: {
                        Text("Chỉ lọc link")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
            }

            if appState.isBusy, let progress = appState.downloadProgress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                        .tint(.accentColor)
                    Text("Tiến độ tải: \(Int(progress * 100))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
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
            HStack(spacing: 6) {
                Label("Link sạch", systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)

                Label(result.platform.displayName, systemImage: result.platform.iconName)
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(.tint)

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

            Button {
                showingVideoEditor = true
            } label: {
                Label("Xoay / Lật / Cắt & Lọc màu Video MP4", systemImage: "crop.rotate")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
            }
            .buttonStyle(.bordered)

            Divider()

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
            Label("Tính năng nổi bật trên TikKit", systemImage: "bolt.fill")
                .font(.headline)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 6) {
                Text("1. **Đa nền tảng & Cobalt v10:** Lọc link sạch cho TikTok, IG, YouTube, X, Threads, Facebook; hỗ trợ API Key (Keychain) & tự fallback TikWM.")
                Text("2. **Xoay / Lật & Chỉnh Video MP4:** Xoay 90°/180°/270°, lật ngang/dọc, cắt đoạn, đổi tốc độ, tắt tiếng & bộ lọc màu (Sống động, Trắng đen, Retro, Meme Cháy).")
                Text("3. **Studio GIF / Sticker AI Pro:** Filmstrip timeline, **Tua ngược & Boomerang**, nghiêng góc Sticker (`-30°..+30°`), chọn từng chủ thể Vision AI & chữ meme Trên/Dưới.")
                Text("4. **Kho Meme Pro & Phím tắt:** Xem trước & xoay nhanh trong Kho/Lightbox, yêu thích, gắn thẻ, sao lưu `.zip` cho SideStore & Apple Shortcuts.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
