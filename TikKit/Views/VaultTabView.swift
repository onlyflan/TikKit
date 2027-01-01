import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum VaultFilter: Equatable {
    case all
    case favorites
    case kind(VaultItemKind)
    case tag(String)
}

struct VaultTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore
    let onOpenSettings: () -> Void

    @State private var selectedFilter: VaultFilter = .all
    @State private var searchText = ""
    @State private var previewingGIFItem: VaultItem?
    @State private var renamingItem: VaultItem?
    @State private var renameDraft = ""
    @State private var editingTagsItem: VaultItem?
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false
    @State private var showingClearConfirm = false
    @State private var showingZipImporter = false
    @State private var pendingRestoreURL: URL?
    @State private var showingRestoreModeDialog = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var filteredItems: [VaultItem] {
        vaultStore.items.filter { item in
            let matchesFilter: Bool
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .favorites:
                matchesFilter = item.isFavorite
            case .kind(let kind):
                matchesFilter = item.kind == kind
            case .tag(let tag):
                matchesFilter = item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty
                || item.title.lowercased().contains(q)
                || item.subtitle.lowercased().contains(q)
                || item.kind.displayName.lowercased().contains(q)
                || item.tags.contains { $0.lowercased().contains(q) }
            return matchesFilter && matchesQuery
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
                    VStack(spacing: 16) {
                        ContentUnavailableView(
                            "Kho Meme còn trống",
                            systemImage: "tray",
                            description: Text("Các GIF, Sticker AI, Ảnh HD và MP3 bạn tạo sẽ tự động lưu tại đây để 1 chạm Copy gửi Messenger mọi lúc.")
                        )
                        Button {
                            showingZipImporter = true
                        } label: {
                            Label("Khôi phục từ file sao lưu .zip", systemImage: "arrow.down.doc.fill")
                        }
                        .buttonStyle(.bordered)
                    }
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
                                                    previewingGIFItem = item
                                                },
                                                onToggleFavorite: {
                                                    vaultStore.toggleFavorite(item)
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
                                                onRename: {
                                                    renameDraft = item.title
                                                    renamingItem = item
                                                },
                                                onEditTags: {
                                                    editingTagsItem = item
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
                                                onToggleFavorite: { vaultStore.toggleFavorite(item) },
                                                onRename: {
                                                    renameDraft = item.title
                                                    renamingItem = item
                                                },
                                                onEditTags: { editingTagsItem = item },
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
            .searchable(text: $searchText, prompt: "Tìm meme, sticker, tag, nhạc...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            exportBackup()
                        } label: {
                            Label("Sao lưu Kho Meme (.zip)", systemImage: "square.and.arrow.up.on.square")
                        }
                        .disabled(vaultStore.items.isEmpty)

                        Button {
                            showingZipImporter = true
                        } label: {
                            Label("Khôi phục từ file .zip", systemImage: "arrow.down.doc")
                        }

                        if !vaultStore.items.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                showingClearConfirm = true
                            } label: {
                                Label("Xoá toàn bộ Kho", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Sao lưu & quản lý Kho Meme")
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
            .confirmationDialog(
                "Chọn cách khôi phục từ file .zip",
                isPresented: $showingRestoreModeDialog,
                titleVisibility: .visible
            ) {
                Button("Gộp thêm vào Kho hiện tại") {
                    performRestore(mode: .merge)
                }
                Button("Thay thế toàn bộ Kho hiện tại", role: .destructive) {
                    performRestore(mode: .replace)
                }
                Button("Huỷ", role: .cancel) {
                    pendingRestoreURL = nil
                }
            }
            .alert("Đổi tên mục", isPresented: Binding(
                get: { renamingItem != nil },
                set: { if !$0 { renamingItem = nil } }
            )) {
                TextField("Tên mới", text: $renameDraft)
                Button("Lưu") {
                    if let target = renamingItem {
                        vaultStore.rename(target, to: renameDraft)
                        appState.showToast("Đã đổi tên!")
                    }
                    renamingItem = nil
                }
                Button("Huỷ", role: .cancel) {
                    renamingItem = nil
                }
            }
            .sheet(item: $editingTagsItem) { item in
                VaultTagEditorSheet(
                    item: item,
                    existingTags: vaultStore.allTags,
                    onSave: { newTags in
                        vaultStore.updateTags(for: item, tags: newTags)
                        appState.showToast("Đã cập nhật thẻ!")
                    }
                )
            }
            .sheet(item: $previewingGIFItem) { item in
                VaultMediaPreviewSheet(
                    item: item,
                    fileURL: vaultStore.fileURL(for: item),
                    onCopy: { transformedImage in
                        if let transformedImage {
                            if item.kind == .sticker, let pngData = transformedImage.pngData() {
                                MediaExportHelper.copyStickerPNGToPasteboard(pngData)
                                appState.showToast("Đã copy Sticker đã xoay/lật!")
                            } else {
                                MediaExportHelper.copyImageToPasteboard(transformedImage)
                                appState.showToast("Đã copy Ảnh đã xoay/lật!")
                            }
                        } else {
                            copyItem(item)
                        }
                    },
                    onShare: { transformedFileURL in
                        let targetURL = transformedFileURL ?? vaultStore.fileURL(for: item)
                        previewingGIFItem = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            shareItems = [targetURL]
                            showingShareSheet = true
                        }
                    },
                    onSavePhotos: { transformedImage in
                        if let transformedImage, let pngData = transformedImage.pngData() {
                            Task {
                                do {
                                    try await MediaExportHelper.saveImageDataToPhotos(pngData, fileExtension: "png")
                                    appState.showToast("Đã lưu ảnh đã xoay/lật vào Thư viện ảnh!")
                                } catch {
                                    appState.errorMessage = error.localizedDescription
                                }
                            }
                        } else {
                            Task { await saveToPhotos(item) }
                        }
                    },
                    onSendToSticker: { image in
                        previewingGIFItem = nil
                        appState.setDirectStickerImage(image, label: item.title)
                        appState.showToast("Đã nạp ảnh vào Sticker AI!")
                    }
                )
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
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "Tất cả (\(vaultStore.items.count))", filter: .all)
                let favCount = vaultStore.items.filter { $0.isFavorite }.count
                filterChip(title: "★ Yêu thích (\(favCount))", filter: .favorites)
                ForEach(VaultItemKind.allCases) { kind in
                    let count = vaultStore.items.filter { $0.kind == kind }.count
                    filterChip(title: "\(kind.displayName) (\(count))", filter: .kind(kind))
                }
                ForEach(vaultStore.allTags, id: \.self) { tag in
                    filterChip(title: "#\(tag)", filter: .tag(tag))
                }
            }
        }
    }

    private func filterChip(title: String, filter: VaultFilter) -> some View {
        let isSelected = selectedFilter == filter
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedFilter = filter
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
            let ext = url.pathExtension.lowercased()
            switch item.kind {
            case .gif:
                if ext == "png" {
                    MediaExportHelper.copyStickerPNGToPasteboard(data)
                    appState.showToast("Đã copy APNG! Dán thẳng vào iMessage / Telegram / Zalo")
                } else {
                    MediaExportHelper.copyGIFToPasteboard(data)
                    appState.showToast("Đã copy GIF! Dán thẳng vào Messenger / Zalo")
                }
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

private struct VaultVisualCard: View {
    let item: VaultItem
    let fileURL: URL
    let onTapPreview: () -> Void
    let onToggleFavorite: () -> Void
    let onCopy: () -> Void
    let onShare: () -> Void
    let onSavePhotos: () -> Void
    let onSendToSticker: () -> Void
    let onRename: () -> Void
    let onEditTags: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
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

                VStack {
                    HStack {
                        Label(item.kind.displayName, systemImage: item.kind.iconName)
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.68), in: Capsule())

                        Spacer()

                        Button(action: onToggleFavorite) {
                            Image(systemName: item.isFavorite ? "star.fill" : "star")
                                .font(.caption.bold())
                                .foregroundStyle(item.isFavorite ? .yellow : .white)
                                .padding(5)
                                .background(Color.black.opacity(0.55), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.isFavorite ? "Bỏ yêu thích" : "Yêu thích")
                    }
                    .padding(6)
                    Spacer()
                }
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

            if !item.tags.isEmpty {
                Text(item.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
            }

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
                    Button(action: onTapPreview) {
                        Label(
                            item.kind == .gif ? "Xem động" : "Xem lớn & Xoay nhanh",
                            systemImage: item.kind == .gif ? "play.rectangle.fill" : "crop.rotate"
                        )
                    }
                    if item.kind == .frame {
                        Button(action: onSendToSticker) {
                            Label("Tách nền Sticker AI", systemImage: "wand.and.stars")
                        }
                    }
                    Button(action: onToggleFavorite) {
                        Label(item.isFavorite ? "Bỏ yêu thích" : "Thêm vào yêu thích", systemImage: item.isFavorite ? "star.slash" : "star.fill")
                    }
                    Button(action: onRename) {
                        Label("Đổi tên", systemImage: "pencil")
                    }
                    Button(action: onEditTags) {
                        Label("Gắn thẻ (Tags)", systemImage: "tag")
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
    let onToggleFavorite: () -> Void
    let onRename: () -> Void
    let onEditTags: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        HStack(spacing: 10) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if item.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                Text("\(item.subtitle) • \(MediaExportHelper.formatByteCount(item.fileSizeBytes))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !item.tags.isEmpty {
                    Text(item.tags.map { "#\($0)" }.joined(separator: " "))
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Menu {
                Button(action: onToggleFavorite) {
                    Label(item.isFavorite ? "Bỏ yêu thích" : "Yêu thích", systemImage: item.isFavorite ? "star.slash" : "star.fill")
                }
                Button(action: onRename) {
                    Label("Đổi tên", systemImage: "pencil")
                }
                Button(action: onEditTags) {
                    Label("Gắn thẻ (Tags)", systemImage: "tag")
                }
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("Xoá", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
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

        let playerItem = AVPlayerItem(url: fileURL)
        let newPlayer = AVPlayer(playerItem: playerItem)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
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

private struct VaultTagEditorSheet: View {
    let item: VaultItem
    let existingTags: [String]
    let onSave: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTags: Set<String>
    @State private var customTag = ""

    private let presetTags = ["Reaction", "Hài", "Mèo", "Anime", "Nhạc chuông"]

    init(item: VaultItem, existingTags: [String], onSave: @escaping ([String]) -> Void) {
        self.item = item
        self.existingTags = existingTags
        self.onSave = onSave
        _selectedTags = State(initialValue: Set(item.tags))
    }

    private var suggestedTags: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for tag in presetTags + existingTags + Array(selectedTags) {
            let key = tag.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                list.append(tag)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thêm thẻ mới") {
                    HStack {
                        TextField("VD: meme_hot, đi làm...", text: $customTag)
                        Button("Thêm") {
                            let trimmed = customTag.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                selectedTags.insert(trimmed)
                                customTag = ""
                            }
                        }
                        .disabled(customTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Chọn thẻ") {
                    ForEach(suggestedTags, id: \.self) { tag in
                        let isSelected = selectedTags.contains(tag)
                        Button {
                            if isSelected {
                                selectedTags.remove(tag)
                            } else {
                                selectedTags.insert(tag)
                            }
                        } label: {
                            HStack {
                                Text("#\(tag)")
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Gắn thẻ: \(item.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Huỷ") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        onSave(Array(selectedTags).sorted())
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}

private struct VaultMediaPreviewSheet: View {
    let item: VaultItem
    let fileURL: URL
    let onCopy: (UIImage?) -> Void
    let onShare: (URL?) -> Void
    let onSavePhotos: (UIImage?) -> Void
    let onSendToSticker: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var transform: MediaTransform = .identity
    @State private var loadedImage: UIImage?

    private var supportsQuickTransform: Bool {
        item.kind == .sticker || item.kind == .frame
    }

    private var transformedImageIfModified: UIImage? {
        guard supportsQuickTransform, !transform.isIdentity, let loadedImage else { return nil }
        return transform.apply(to: loadedImage)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if item.kind == .gif {
                        if let gifData = try? Data(contentsOf: fileURL) {
                            ZStack {
                                CheckerboardBackground(squareSize: 12)
                                AnimatedGIFView(gifData: gifData)
                                    .padding(12)
                            }
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            ContentUnavailableView("Không thể đọc ảnh động", systemImage: "exclamationmark.triangle")
                        }
                    } else if let loadedImage {
                        let shown = transform.isIdentity ? loadedImage : transform.apply(to: loadedImage)
                        ZStack {
                            if item.kind == .sticker {
                                CheckerboardBackground(squareSize: 12)
                            } else {
                                Color.black.opacity(0.25)
                            }
                            Image(uiImage: shown)
                                .resizable()
                                .scaledToFit()
                                .padding(item.kind == .sticker ? 12 : 4)
                                .animation(.easeInOut(duration: 0.18), value: transform)
                        }
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        ProgressView("Đang tải ảnh...")
                            .frame(height: 220)
                    }

                    Text("\(item.subtitle) • \(MediaExportHelper.formatByteCount(item.fileSizeBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if supportsQuickTransform, loadedImage != nil {
                        MediaTransformControlsView(transform: $transform, title: "Xoay / Lật nhanh")
                            .padding(12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button {
                        onCopy(transformedImageIfModified)
                    } label: {
                        Label("Copy (Dán vào chat)", systemImage: "doc.on.clipboard.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 10) {
                        Button {
                            if let transformed = transformedImageIfModified,
                               let pngData = transformed.pngData() {
                                let tempURL = FileManager.default.temporaryDirectory
                                    .appendingPathComponent("tikkit_vault_rot_\(UUID().uuidString).png")
                                try? pngData.write(to: tempURL, options: .atomic)
                                onShare(tempURL)
                            } else {
                                onShare(nil)
                            }
                        } label: {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            onSavePhotos(transformedImageIfModified)
                        } label: {
                            Label("Lưu vào Ảnh", systemImage: "photo.badge.arrow.down")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                    }

                    if supportsQuickTransform, let loadedImage {
                        Button {
                            let target = transform.isIdentity ? loadedImage : transform.apply(to: loadedImage)
                            onSendToSticker(target)
                        } label: {
                            Label("Mở lại trong Sticker AI", systemImage: "wand.and.stars")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(16)
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                if supportsQuickTransform && loadedImage == nil {
                    loadedImage = UIImage(contentsOfFile: fileURL.path)
                }
            }
        }
    }
}
