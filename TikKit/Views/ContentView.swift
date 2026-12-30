import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var selectedStickerImageItem: PhotosPickerItem?
    @State private var showingStickerImagePicker = false
    @State private var showingSettings = false

    var body: some View {
        @Bindable var appState = appState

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
