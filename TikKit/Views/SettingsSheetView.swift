import SwiftUI
import UniformTypeIdentifiers

struct SettingsSheetView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false
    @State private var showingZipImporter = false
    @State private var pendingRestoreURL: URL?
    @State private var showingRestoreModeDialog = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
    }

    var body: some View {
        @Bindable var appState = appState

        NavigationStack {
            Form {
                Section("Hành vi mặc định") {
                    Toggle("Tự phát hiện link vừa copy (Smart Clipboard)", isOn: $appState.smartClipboardEnabled)
                    Toggle("Tự động copy link sạch vào Clipboard", isOn: $appState.autoCopyCleanLink)
                    Toggle("Ưu tiên tải video chất lượng HD (1080p)", isOn: $appState.preferHDVideo)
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

                    SecureField("Cobalt API Key (tuỳ chọn)", text: $appState.cobaltAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Toggle("Tự động chuyển sang TikWM nếu Cobalt lỗi", isOn: $appState.enableFallbackResolver)
                } header: {
                    Text("API phân giải video (Cobalt v10+ / TikWM)")
                } footer: {
                    Text("Để trống sẽ dùng TikWM API công khai cho TikTok. Khi nhập URL Cobalt tự host (hỗ trợ cả HTTP mạng LAN), bạn có thể tải thêm Instagram, YouTube Shorts, X, Threads & Facebook. API Key được lưu an toàn trong Keychain.")
                }

                Section {
                    LabeledContent("Kho Meme", value: "\(vaultStore.items.count) mục • \(MediaExportHelper.formatByteCount(vaultStore.totalSizeBytes))")
                    Button {
                        exportBackup()
                    } label: {
                        Label("Sao lưu Kho Meme ra file .zip", systemImage: "square.and.arrow.up.on.square")
                    }
                    .disabled(vaultStore.items.isEmpty)

                    Button {
                        showingZipImporter = true
                    } label: {
                        Label("Khôi phục Kho Meme từ .zip", systemImage: "arrow.down.doc")
                    }

                    Button("Dọn toàn bộ Kho Meme", role: .destructive) {
                        vaultStore.clearAll()
                        appState.showToast("Đã dọn sạch Kho Meme")
                    }
                    Button("Dọn file video / GIF / MP3 tạm", role: .destructive) {
                        appState.clearTemporaryCache()
                    }
                } header: {
                    Text("Lưu trữ & Sao lưu SideStore")
                } footer: {
                    Text("Nên sao lưu file .zip lên iCloud Drive / Tệp định kỳ để giữ nguyên bộ sưu tập meme nếu cần cài lại qua SideStore.")
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: appVersion)
                    LabeledContent("Tách nền AI", value: "Apple Vision (On-Device)")
                    LabeledContent("Tách lời thoại", value: "Apple Speech")
                    LabeledContent("Phím tắt iOS", value: "Hỗ trợ App Intents / Action Button")
                    LabeledContent("Chế độ cài", value: "Personal Sideload (2 App IDs)")
                }
            }
            .navigationTitle("Cài đặt")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: shareItems)
            }
            .fileImporter(
                isPresented: $showingZipImporter,
                allowedContentTypes: [.zip],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        pendingRestoreURL = url
                        showingRestoreModeDialog = true
                    }
                case .failure(let error):
                    appState.errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog(
                "Chọn cách khôi phục từ file .zip",
                isPresented: $showingRestoreModeDialog,
                titleVisibility: .visible
            ) {
                Button("Gộp thêm vào Kho hiện tại") { performRestore(mode: .merge) }
                Button("Thay thế toàn bộ Kho hiện tại", role: .destructive) { performRestore(mode: .replace) }
                Button("Huỷ", role: .cancel) { pendingRestoreURL = nil }
            }
        }
    }

    private func exportBackup() {
        do {
            let zipURL = try vaultStore.exportBackupZip()
            shareItems = [zipURL]
            showingShareSheet = true
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }

    private func performRestore(mode: VaultRestoreMode) {
        guard let url = pendingRestoreURL else { return }
        pendingRestoreURL = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let count = try vaultStore.restoreBackupZip(from: url, mode: mode)
            appState.showToast("Đã khôi phục \(count) mục vào Kho Meme!")
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }
}
