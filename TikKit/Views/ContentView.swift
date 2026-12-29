import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var showingHistory = false
    @State private var showingSettings = false
    @State private var linkShareItems: [Any] = []
    @State private var showingLinkShareSheet = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 16) {
                        inputCard

                        if let error = appState.errorMessage {
                            errorBanner(error)
                        }

                        if let clean = appState.cleanResult {
                            cleanLinkCard(clean)
                        }

                        if let videoURL = appState.videoURL {
                            studioSection(videoURL: videoURL)
                        } else {
                            emptyGuideCard
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 72)
                }

                if let toast = appState.toastMessage {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.86), in: Capsule())
                        .shadow(radius: 8)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("TikKit")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingHistory = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("Lịch sử link sạch")

                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Cài đặt")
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
            .sheet(isPresented: $showingHistory) {
                HistorySheetView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheetView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showingLinkShareSheet) {
                ShareSheetPresenter(items: linkShareItems)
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
                            Image(systemName: "sparkles")
                            Text("Làm sạch & Tải video")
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
                showingPhotoPicker = true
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
                        linkShareItems = [url]
                    } else {
                        linkShareItems = [result.cleanURL]
                    }
                    showingLinkShareSheet = true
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

    private func studioSection(videoURL: URL) -> some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.videoTitle.isEmpty ? "Video đã sẵn sàng" : appState.videoTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(appState.videoAuthor) • \(String(format: "%.1fs", appState.videoDuration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await appState.saveLoadedVideoToPhotos() }
                } label: {
                    Label("Lưu MP4", systemImage: "arrow.down.circle")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 4)

            Picker("Chế độ", selection: $appState.studioMode) {
                ForEach(StudioMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            switch appState.studioMode {
            case .gif:
                GIFStudioView(
                    videoURL: videoURL,
                    duration: appState.videoDuration,
                    onToast: { appState.showToast($0) },
                    onError: { appState.errorMessage = $0 }
                )
            case .sticker:
                StickerStudioView(
                    videoURL: videoURL,
                    duration: appState.videoDuration,
                    onToast: { appState.showToast($0) },
                    onError: { appState.errorMessage = $0 }
                )
            }
        }
    }

    private var emptyGuideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Cách dùng siêu nhanh từ TikTok", systemImage: "bolt.fill")
                .font(.headline)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 6) {
                Text("1. Trong app TikTok, bấm nút **Chia sẻ (Share)** → chọn **Thêm (...)** → chọn **TikKit**.")
                Text("2. Popup TikKit sẽ tự xoá toàn bộ mã theo dõi người share để bạn **Copy Link Sạch** ngay.")
                Text("3. Hoặc bấm **Mở trong TikKit** để tải video → cắt **GIF** hoặc tách nền **AI Sticker** gửi thẳng qua **Messenger / Zalo / iMessage**.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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

private struct HistorySheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if appState.history.isEmpty {
                    ContentUnavailableView(
                        "Chưa có lịch sử",
                        systemImage: "clock",
                        description: Text("Các link TikTok bạn làm sạch sẽ xuất hiện tại đây.")
                    )
                } else {
                    List {
                        ForEach(appState.history) { item in
                            VStack(alignment: .leading, spacing: 6) {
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
                                        dismiss()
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
            .navigationTitle("Link đã làm sạch")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !appState.history.isEmpty {
                        Button("Xoá hết", role: .destructive) {
                            appState.clearHistory()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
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
                    Button("Dọn file video / GIF tạm", role: .destructive) {
                        appState.clearTemporaryCache()
                    }
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: "1.0.0")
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
