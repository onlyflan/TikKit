import SwiftUI

struct SettingsSheetView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore
    @Environment(\.dismiss) private var dismiss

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
