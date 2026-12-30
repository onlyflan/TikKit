import AVFoundation
import SwiftUI
import UIKit

struct VaultTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore
    let onOpenSettings: () -> Void

    @State private var selectedFilter: VaultItemKind? = nil
    @State private var searchText = ""
    @State private var previewingGIFItem: VaultItem?
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false
    @State private var showingClearConfirm = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var filteredItems: [VaultItem] {
        vaultStore.items.filter { item in
            let matchesKind = (selectedFilter == nil) || (item.kind == selectedFilter)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty
                || item.title.lowercased().contains(q)
                || item.subtitle.lowercased().contains(q)
                || item.kind.displayName.lowercased().contains(q)
            return matchesKind && matchesQuery
        }
    }

    private var visualItems: [VaultItem] {
        filteredItems.filter { $0.kind != .audio }
    }

    private var audioItems: [VaultItem] {
        filteredItems.filter { $0.kind == .audio }
    }

    var body: some View {
        NavigationStack {
            Group {
                if vaultStore.items.isEmpty {
                    ContentUnavailableView(
                        "Kho Meme còn trống",
                        systemImage: "tray",
                        description: Text("Các GIF, Sticker AI, Ảnh HD và MP3 bạn tạo sẽ tự động lưu tại đây để 1 chạm Copy gửi Messenger mọi lúc.")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            filterBar

                            if filteredItems.isEmpty {
                                ContentUnavailableView.search(text: searchText)
                                    .padding(.top, 24)
                            } else {
                                if !visualItems.isEmpty {
                                    LazyVGrid(columns: gridColumns, spacing: 12) {
                                        ForEach(visualItems) { item in
                                            VaultVisualCard(
                                                item: item,
                                                fileURL: vaultStore.fileURL(for: item),
                                                onTapPreview: {
                                                    if item.kind == .gif {
                                                        previewingGIFItem = item
                                                    }
                                                },
                                                onCopy: { copyItem(item) },
                                                onShare: {
                                                    shareItems = [vaultStore.fileURL(for: item)]
                                                    showingShareSheet = true
                                                },
                                                onSavePhotos: {
                                                    Task { await saveToPhotos(item) }
                                                },
                                                onSendToSticker: {
                                                    let url = vaultStore.fileURL(for: item)
                                                    if let img = UIImage(contentsOfFile: url.path) {
                                                        appState.setDirectStickerImage(img, label: item.title)
                                                        appState.showToast("Đã nạp ảnh vào Sticker AI!")
                                                    }
                                                },
                                                onDelete: {
                                                    vaultStore.delete(item)
                                                    appState.showToast("Đã xoá khỏi Kho")
                                                }
                                            )
                                        }
                                    }
                                }

                                if !audioItems.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Label("Âm thanh đã lưu", systemImage: "music.note.list")
                                            .font(.headline)
                                            .padding(.top, visualItems.isEmpty ? 0 : 8)

                                        ForEach(audioItems) { item in
                                            VaultAudioRow(
                                                item: item,
                                                fileURL: vaultStore.fileURL(for: item),
                                                onShare: {
                                                    shareItems = [vaultStore.fileURL(for: item)]
                                                    showingShareSheet = true
                                                },
                                                onDelete: {
                                                    vaultStore.delete(item)
                                                    appState.showToast("Đã xoá âm thanh khỏi Kho")
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                }
            }
            .navigationTitle("Kho Meme")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Tìm meme, sticker, nhạc...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !vaultStore.items.isEmpty {
                        Button("Xoá hết", role: .destructive) {
                            showingClearConfirm = true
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
            .confirmationDialog(
                "Xoá toàn bộ Kho Meme?",
                isPresented: $showingClearConfirm,
                titleVisibility: .visible
            ) {
                Button("Xoá tất cả (\(MediaExportHelper.formatByteCount(vaultStore.totalSizeBytes)))", role: .destructive) {
                    vaultStore.clearAll()
                    appState.showToast("Đã dọn sạch Kho Meme")
                }
                Button("Huỷ", role: .cancel) {}
            }
            .sheet(item: $previewingGIFItem) { item in
                VaultGIFPreviewSheet(
                    item: item,
                    fileURL: vaultStore.fileURL(for: item),
                    onCopy: { copyItem(item) },
                    onShare: {
                        previewingGIFItem = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            shareItems = [vaultStore.fileURL(for: item)]
                            showingShareSheet = true
                        }
                    },
                    onSavePhotos: {
                        Task { await saveToPhotos(item) }
                    }
                )
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: shareItems)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "Tất cả (\(vaultStore.items.count))", kind: nil)
                ForEach(VaultItemKind.allCases) { kind in
                    let count = vaultStore.items.filter { $0.kind == kind }.count
                    filterChip(title: "\(kind.displayName) (\(count))", kind: kind)
                }
            }
        }
    }

    private func filterChip(title: String, kind: VaultItemKind?) -> some View {
        let isSelected = selectedFilter == kind
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedFilter = kind
            }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.15),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func copyItem(_ item: VaultItem) {
        let url = vaultStore.fileURL(for: item)
        do {
            let data = try Data(contentsOf: url)
            switch item.kind {
            case .gif:
                MediaExportHelper.copyGIFToPasteboard(data)
                appState.showToast("Đã copy GIF! Dán thẳng vào Messenger / Zalo")
            case .sticker:
                MediaExportHelper.copyStickerPNGToPasteboard(data)
                appState.showToast("Đã copy Sticker trong suốt! Dán thẳng vào Messenger")
            case .frame:
                if let img = UIImage(data: data) {
                    MediaExportHelper.copyImageToPasteboard(img)
                    appState.showToast("Đã copy Ảnh HD!")
                }
            case .audio:
                shareItems = [url]
                showingShareSheet = true
            }
        } catch {
            appState.errorMessage = "Không đọc được file trong Kho: \(error.localizedDescription)"
        }
    }

    private func saveToPhotos(_ item: VaultItem) async {
        let url = vaultStore.fileURL(for: item)
        do {
            try await MediaExportHelper.saveFileToPhotos(url, isVideo: false)
            appState.showToast("Đã lưu \(item.kind.displayName) vào Thư viện ảnh!")
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }
}

private struct VaultVisualCard: View {
    let item: VaultItem
    let fileURL: URL
    let onTapPreview: () -> Void
    let onCopy: () -> Void
    let onShare: () -> Void
    let onSavePhotos: () -> Void
    let onSendToSticker: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if item.kind == .sticker || item.kind == .gif {
                    CheckerboardBackground(squareSize: 8)
                } else {
                    Color.black.opacity(0.2)
                }

                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(item.kind == .sticker ? 6 : 0)
                } else {
                    Image(systemName: item.kind.iconName)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Label(item.kind.displayName, systemImage: item.kind.iconName)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.68), in: Capsule())
                    .padding(6)
            }
            .frame(height: 136)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture {
                onTapPreview()
            }
            .task(id: item.id) {
                thumbnail = await ThumbnailCache.shared.thumbnail(for: fileURL, maxPixelSize: 320)
            }

            Text(item.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)

            Text("\(MediaExportHelper.formatByteCount(item.fileSizeBytes)) • \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 6) {
                Button {
                    onCopy()
                } label: {
                    Label("Copy", systemImage: "doc.on.clipboard.fill")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)

                Menu {
                    if item.kind == .gif {
                        Button(action: onTapPreview) {
                            Label("Xem GIF động", systemImage: "play.rectangle.fill")
                        }
                    }
                    if item.kind == .frame {
                        Button(action: onSendToSticker) {
                            Label("Tách nền Sticker AI", systemImage: "wand.and.stars")
                        }
                    }
                    Button(action: onSavePhotos) {
                        Label("Lưu vào Ảnh", systemImage: "photo.badge.arrow.down")
                    }
                    Button(action: onShare) {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button(role: .destructive, action: onDelete) {
                        Label("Xoá khỏi Kho", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct VaultAudioRow: View {
    let item: VaultItem
    let fileURL: URL
    let onShare: () -> Void
    let onDelete: () -> Void

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        HStack(spacing: 12) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(item.subtitle) • \(MediaExportHelper.formatByteCount(item.fileSizeBytes))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDisappear {
            stopPlayback()
        }
    }

    private func togglePlayback() {
        if isPlaying {
            stopPlayback()
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(url: fileURL)
        let newPlayer = AVPlayer(playerItem: item)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            stopPlayback()
        }
        player = newPlayer
        newPlayer.play()
        isPlaying = true
    }

    private func stopPlayback() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player = nil
        isPlaying = false
    }
}

private struct VaultGIFPreviewSheet: View {
    let item: VaultItem
    let fileURL: URL
    let onCopy: () -> Void
    let onShare: () -> Void
    let onSavePhotos: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let gifData = try? Data(contentsOf: fileURL) {
                    ZStack {
                        CheckerboardBackground(squareSize: 12)
                        AnimatedGIFView(gifData: gifData)
                            .padding(12)
                    }
                    .frame(maxHeight: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    ContentUnavailableView("Không thể đọc GIF", systemImage: "exclamationmark.triangle")
                }

                Text("\(item.subtitle) • \(MediaExportHelper.formatByteCount(item.fileSizeBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    onCopy()
                } label: {
                    Label("Copy GIF (Dán vào Messenger)", systemImage: "doc.on.clipboard.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                HStack(spacing: 10) {
                    Button(action: onShare) {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)

                    Button(action: onSavePhotos) {
                        Label("Lưu vào Ảnh", systemImage: "photo.badge.arrow.down")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding(16)
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
