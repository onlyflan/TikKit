import SwiftUI
import UIKit

struct SlideGalleryCard: View {
    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore

    @State private var selectedLightboxIndex: Int?
    @State private var secondsPerSlide: Double = 2.0
    @State private var includeMusic: Bool = true
    @State private var isExportingSlideshow = false
    @State private var slideshowProgress: Double = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var exportedVideoURL: URL?
    @State private var exportedGIF: GIFExportResult?
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "photo.stack.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)

                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.videoTitle.isEmpty ? "Bài Slide ảnh TikTok" : appState.videoTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("\(appState.videoAuthor) • \(appState.slideImageURLs.count) ảnh gốc")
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

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(appState.slideImageURLs.enumerated()), id: \.offset) { index, url in
                    ZStack(alignment: .topLeading) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            case .failure:
                                ZStack {
                                    Color.secondary.opacity(0.15)
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                            default:
                                ZStack {
                                    Color.secondary.opacity(0.12)
                                    ProgressView()
                                }
                            }
                        }
                        .frame(height: 118)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedLightboxIndex = index
                        }

                        Text("#\(index + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(5)
                    }
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 4) {
                            Button {
                                Task { await appState.saveSingleSlideToPhotos(url: url, index: index) }
                            } label: {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Color.black.opacity(0.65), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Lưu ảnh #\(index + 1)")

                            Spacer()

                            Button {
                                Task { await appState.sendSlideToStickerStudio(url: url, index: index) }
                            } label: {
                                Image(systemName: "wand.and.stars")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Color.accentColor.opacity(0.9), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tạo Sticker từ ảnh #\(index + 1)")
                        }
                        .padding(5)
                    }
                    .contextMenu {
                        Button {
                            selectedLightboxIndex = index
                        } label: {
                            Label("Xem phóng to", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                        Button {
                            Task { await appState.saveSingleSlideToPhotos(url: url, index: index) }
                        } label: {
                            Label("Lưu ảnh #\(index + 1) về Ảnh", systemImage: "photo.badge.arrow.down")
                        }
                        Button {
                            Task { await appState.sendSlideToStickerStudio(url: url, index: index) }
                        } label: {
                            Label("Tách nền tạo Sticker AI", systemImage: "wand.and.stars")
                        }
                    }
                }
            }

            if appState.isSavingSlides {
                ProgressView(value: appState.slideSaveProgress)
                    .tint(.accentColor)
            }

            Button {
                Task { await appState.saveAllSlidesToPhotos() }
            } label: {
                HStack(spacing: 6) {
                    if appState.isSavingSlides {
                        ProgressView()
                            .tint(.white)
                        Text("Đang lưu ảnh... \(Int(appState.slideSaveProgress * 100))%")
                    } else {
                        Image(systemName: "square.and.arrow.down.on.square.fill")
                        Text("Lưu tất cả \(appState.slideImageURLs.count) ảnh về Ảnh")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isSavingSlides)

            if appState.musicDownloadURL != nil {
                Button {
                    Task { await appState.prepareAudioDownload(vaultStore: vaultStore) }
                } label: {
                    HStack(spacing: 6) {
                        if appState.isExportingAudio {
                            ProgressView()
                        } else {
                            Image(systemName: "music.note")
                        }
                        Text("Tải MP3 nhạc nền")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .disabled(appState.isExportingAudio)
            }

            Divider()

            // Slideshow Export Studio
            VStack(alignment: .leading, spacing: 10) {
                Label("Ghép Slide thành Video / GIF", systemImage: "film.stack.fill")
                    .font(.subheadline.weight(.semibold))

                HStack {
                    Text("Mỗi ảnh")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Thời lượng", selection: $secondsPerSlide) {
                        Text("1.5s").tag(1.5)
                        Text("2.0s").tag(2.0)
                        Text("3.0s").tag(3.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)
                }

                if appState.musicDownloadURL != nil {
                    Toggle("Lồng nhạc nền gốc (tự nhỏ dần cuối)", isOn: $includeMusic)
                        .font(.caption)
                }

                HStack(spacing: 8) {
                    Button {
                        startExportVideo()
                    } label: {
                        Label("Ghép Video MP4", systemImage: "film")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isExportingSlideshow)

                    Button {
                        startExportGIF()
                    } label: {
                        Label("Ghép thành GIF", systemImage: "sparkles.rectangle.stack")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isExportingSlideshow)
                }

                if isExportingSlideshow {
                    HStack(spacing: 8) {
                        ProgressView(value: slideshowProgress)
                            .tint(.accentColor)
                        Text("\(Int(slideshowProgress * 100))%")
                            .font(.caption2.monospacedDigit())
                        Button("Huỷ", role: .destructive) {
                            exportTask?.cancel()
                            isExportingSlideshow = false
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                if let exportedVideoURL {
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                do {
                                    try await MediaExportHelper.saveFileToPhotos(exportedVideoURL, isVideo: true)
                                    appState.showToast("Đã lưu Video Slideshow vào Ảnh!")
                                } catch {
                                    appState.errorMessage = error.localizedDescription
                                }
                            }
                        } label: {
                            Label("Lưu MP4", systemImage: "photo.badge.arrow.down")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            shareItems = [exportedVideoURL]
                            showingShareSheet = true
                        } label: {
                            Label("Chia sẻ MP4", systemImage: "square.and.arrow.up")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if let exportedGIF {
                    VStack(spacing: 8) {
                        AnimatedGIFView(gifData: exportedGIF.data)
                            .frame(height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack(spacing: 8) {
                            Button {
                                MediaExportHelper.copyGIFToPasteboard(exportedGIF.data)
                                appState.showToast("Đã copy GIF Slideshow!")
                            } label: {
                                Label("Copy GIF", systemImage: "doc.on.clipboard.fill")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button {
                                Task {
                                    do {
                                        try await MediaExportHelper.saveFileToPhotos(exportedGIF.fileURL)
                                        appState.showToast("Đã lưu GIF Slideshow vào Ảnh!")
                                    } catch {
                                        appState.errorMessage = error.localizedDescription
                                    }
                                }
                            } label: {
                                Label("Lưu GIF", systemImage: "photo.badge.arrow.down")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            Text("Mẹo: Chạm vào bất kỳ ảnh nào để phóng to toàn màn hình hoặc chạm nút đũa phép để tách nền tạo Sticker AI.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onDisappear {
            exportTask?.cancel()
        }
        .fullScreenCover(item: Binding(
            get: { selectedLightboxIndex.map { LightboxIndex(value: $0) } },
            set: { selectedLightboxIndex = $0?.value }
        )) { selection in
            SlideLightboxSheet(
                imageURLs: appState.slideImageURLs,
                initialIndex: selection.value
            )
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareSheetPresenter(items: shareItems)
        }
    }

    private func startExportVideo() {
        exportTask?.cancel()
        exportedVideoURL = nil
        isExportingSlideshow = true
        slideshowProgress = 0
        let urls = appState.slideImageURLs
        let music = includeMusic ? appState.musicDownloadURL : nil
        let seconds = secondsPerSlide

        exportTask = Task {
            do {
                let outputURL = try await SlideshowExporter.exportSlideshowVideo(
                    imageURLs: urls,
                    musicURL: music,
                    secondsPerSlide: seconds,
                    includeMusic: includeMusic
                ) { progress in
                    Task { @MainActor in slideshowProgress = progress }
                }
                try Task.checkCancellation()
                exportedVideoURL = outputURL
                appState.showToast("Đã ghép xong Video Slideshow!")
            } catch is CancellationError {
                return
            } catch {
                appState.errorMessage = error.localizedDescription
            }
            isExportingSlideshow = false
        }
    }

    private func startExportGIF() {
        exportTask?.cancel()
        exportedGIF = nil
        isExportingSlideshow = true
        slideshowProgress = 0
        let urls = appState.slideImageURLs
        let seconds = secondsPerSlide

        exportTask = Task {
            do {
                let result = try await SlideshowExporter.exportSlideshowGIF(
                    imageURLs: urls,
                    secondsPerSlide: seconds
                ) { progress in
                    Task { @MainActor in slideshowProgress = progress }
                }
                try Task.checkCancellation()
                exportedGIF = result
                if appState.autoSaveToVault {
                    vaultStore.saveFile(
                        from: result.fileURL,
                        kind: .gif,
                        title: appState.videoTitle.isEmpty ? "Slideshow GIF" : appState.videoTitle,
                        subtitle: "Slideshow • \(result.frameCount)f",
                        preferredExtension: "gif"
                    )
                }
                appState.showToast("Đã ghép xong GIF (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
            } catch is CancellationError {
                return
            } catch {
                appState.errorMessage = error.localizedDescription
            }
            isExportingSlideshow = false
        }
    }
}

private struct LightboxIndex: Identifiable {
    let value: Int
    var id: Int { value }
}

private struct SlideLightboxSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let imageURLs: [URL]
    @State private var currentIndex: Int
    @State private var zoomScale: CGFloat = 1.0
    @State private var transform: MediaTransform = .identity

    init(imageURLs: [URL], initialIndex: Int) {
        self.imageURLs = imageURLs
        _currentIndex = State(initialValue: initialIndex)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: $currentIndex) {
                    ForEach(Array(imageURLs.enumerated()), id: \.offset) { idx, url in
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .rotationEffect(.degrees(idx == currentIndex ? Double(transform.rotation.degrees) : 0))
                                    .scaleEffect(
                                        x: (idx == currentIndex && transform.flipHorizontal) ? -zoomScale : zoomScale,
                                        y: (idx == currentIndex && transform.flipVertical) ? -zoomScale : zoomScale
                                    )
                                    .animation(.easeInOut(duration: 0.18), value: transform)
                                    .gesture(
                                        MagnifyGesture()
                                            .onChanged { value in
                                                zoomScale = max(1.0, min(4.0, value.magnification))
                                            }
                                            .onEnded { _ in
                                                if zoomScale < 1.1 {
                                                    withAnimation(.spring()) { zoomScale = 1.0 }
                                                }
                                            }
                                    )
                            case .failure:
                                Image(systemName: "photo")
                                    .font(.largeTitle)
                                    .foregroundStyle(.white.opacity(0.6))
                            default:
                                ProgressView()
                                    .tint(.white)
                            }
                        }
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .onChange(of: currentIndex) { _, _ in
                    zoomScale = 1.0
                    transform.reset()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 6) {
                        Text("\(currentIndex + 1) / \(imageURLs.count)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                        if let badge = transform.summaryLabel {
                            Text(badge)
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.8), in: Capsule())
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            transform.rotateRight()
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: "rotate.right")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Xoay phải 90 độ")

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            transform.toggleFlipHorizontal()
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .foregroundStyle(transform.flipHorizontal ? Color.accentColor : .white)
                    }
                    .accessibilityLabel("Lật ngang ảnh")

                    Button("Đóng") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        let url = imageURLs[currentIndex]
                        let currentTransform = transform
                        let idx = currentIndex
                        Task {
                            if currentTransform.isIdentity {
                                await appState.saveSingleSlideToPhotos(url: url, index: idx)
                            } else {
                                do {
                                    let data = try await TikTokVideoResolver.downloadImageData(from: url)
                                    guard let img = UIImage(data: data),
                                          let pngData = currentTransform.apply(to: img).pngData() else {
                                        appState.errorMessage = "Không thể xử lý ảnh slide đã xoay."
                                        return
                                    }
                                    try await MediaExportHelper.saveImageDataToPhotos(pngData, fileExtension: "png")
                                    appState.showToast("Đã lưu ảnh #\(idx + 1) (đã xoay/lật) vào Ảnh!")
                                } catch {
                                    appState.errorMessage = error.localizedDescription
                                }
                            }
                        }
                    } label: {
                        Label("Lưu ảnh", systemImage: "arrow.down.circle")
                    }
                    Spacer()
                    Button {
                        let url = imageURLs[currentIndex]
                        let currentTransform = transform
                        let idx = currentIndex
                        Task {
                            if let data = try? await TikTokVideoResolver.downloadImageData(from: url),
                               let img = UIImage(data: data) {
                                let finalImg = currentTransform.isIdentity ? img : currentTransform.apply(to: img)
                                MediaExportHelper.copyImageToPasteboard(finalImg)
                                appState.markPasteboardHandled()
                                appState.showToast("Đã copy ảnh #\(idx + 1)!")
                            }
                        }
                    } label: {
                        Label("Copy ảnh", systemImage: "doc.on.doc")
                    }
                    Spacer()
                    Button {
                        let url = imageURLs[currentIndex]
                        let currentTransform = transform
                        let idx = currentIndex
                        dismiss()
                        Task {
                            if currentTransform.isIdentity {
                                await appState.sendSlideToStickerStudio(url: url, index: idx)
                            } else if let data = try? await TikTokVideoResolver.downloadImageData(from: url),
                                      let img = UIImage(data: data) {
                                let finalImg = currentTransform.apply(to: img)
                                appState.setDirectStickerImage(finalImg, label: "Ảnh Slide #\(idx + 1)")
                                appState.showToast("Đã nạp ảnh đã xoay vào Sticker AI!")
                            }
                        }
                    } label: {
                        Label("Sticker AI", systemImage: "wand.and.stars")
                    }
                }
            }
            .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
            .toolbarBackground(Color.black.opacity(0.75), for: .navigationBar, .bottomBar)
        }
    }
}
