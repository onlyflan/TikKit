import SwiftUI

struct StickerStudioView: View {
    let videoURL: URL?
    let duration: Double
    let directImage: UIImage?
    let onToast: (String) -> Void
    let onError: (String) -> Void

    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore

    @State private var selectedTime: Double = 0
    @State private var rawFrameImage: UIImage?
    @State private var previewImageCache: UIImage?
    @State private var previewTask: Task<Void, Never>?
    @State private var isLoadingFrame = false
    @State private var isCapturingHD = false
    @State private var frameExtractTask: Task<Void, Never>?

    @State private var detectionResult: SubjectDetectionResult?
    @State private var isDetectingSubjects = false
    @State private var detectionTask: Task<Void, Never>?

    @State private var style = StickerStyleConfig()
    @State private var isProcessingSticker = false
    @State private var stickerResult: GeneratedStickerResult?
    @State private var savedToVault = false
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private var safeDuration: Double {
        max(0.1, duration)
    }

    private var activeSourceImage: UIImage? {
        directImage ?? rawFrameImage
    }

    private var displayedPreviewImage: UIImage? {
        previewImageCache ?? activeSourceImage
    }

    var body: some View {
        VStack(spacing: 16) {
            // Frame / Direct Image Picker Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(
                        directImage != nil ? "Ảnh đang tách nền" : "Chọn đúng khoảnh khắc",
                        systemImage: directImage != nil ? "photo" : "film"
                    )
                    .font(.headline)
                    Spacer()
                    if directImage == nil {
                        Text(String(format: "%.2fs / %.2fs", selectedTime, safeDuration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.28))

                    if let previewImage = displayedPreviewImage {
                        GeometryReader { geo in
                            let imageRect = fitRect(for: previewImage.size, in: geo.size)
                            let tiltScale: CGFloat = abs(style.tiltDegrees) > 0.2 ? 0.88 : 1.0
                            ZStack {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: imageRect.width, height: imageRect.height)
                                    .scaleEffect(tiltScale)
                                    .rotationEffect(.degrees(style.tiltDegrees))
                                    .position(x: imageRect.midX, y: imageRect.midY)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .contentShape(Rectangle())
                                    .onTapGesture { location in
                                        handleSubjectTap(at: location, imageRect: imageRect)
                                    }

                                // Draw faint subject bounding boxes when > 1 foreground instance is detected
                                if style.removeBackground,
                                   abs(style.tiltDegrees) <= 0.2,
                                   let detectionResult,
                                   detectionResult.instances.count > 1 {
                                    ForEach(detectionResult.instances) { instance in
                                        let isSelected = style.selectedInstanceIDs.isEmpty || style.selectedInstanceIDs.contains(instance.id)
                                        let box = CGRect(
                                            x: imageRect.minX + instance.normalizedBounds.minX * imageRect.width,
                                            y: imageRect.minY + instance.normalizedBounds.minY * imageRect.height,
                                            width: instance.normalizedBounds.width * imageRect.width,
                                            height: instance.normalizedBounds.height * imageRect.height
                                        )
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(
                                                isSelected ? Color.accentColor : Color.white.opacity(0.45),
                                                style: StrokeStyle(lineWidth: isSelected ? 2 : 1, dash: isSelected ? [] : [5, 4])
                                            )
                                            .frame(width: max(12, box.width), height: max(12, box.height))
                                            .position(x: box.midX, y: box.midY)
                                            .allowsHitTesting(false)
                                    }
                                }

                                // Draggable live caption preview inside image bounds
                                DraggableCaptionOverlay(
                                    caption: $style.caption,
                                    containerSize: imageRect.size
                                )
                                .frame(width: imageRect.width, height: imageRect.height)
                                .position(x: imageRect.midX, y: imageRect.midY)
                            }
                        }
                    } else {
                        ProgressView("Đang lấy khung hình...")
                    }

                    if isLoadingFrame {
                        ProgressView()
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .frame(height: 260)

                // Vision AI subject selector chips
                if style.removeBackground {
                    if isDetectingSubjects {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Đang phân tích các chủ thể trong ảnh...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else if let instances = detectionResult?.instances, instances.count > 1 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Chạm trực tiếp lên chủ thể hoặc chọn bên dưới (\(instances.count) chủ thể):")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    subjectChip(title: "Tất cả", isSelected: style.selectedInstanceIDs.isEmpty) {
                                        style.selectedInstanceIDs.removeAll()
                                    }
                                    ForEach(Array(instances.enumerated()), id: \.element.id) { idx, instance in
                                        let selected = style.selectedInstanceIDs.contains(instance.id)
                                        subjectChip(title: "Chủ thể #\(idx + 1)", isSelected: selected) {
                                            toggleInstance(instance.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if directImage == nil, let videoURL {
                    FilmstripScrubberView(
                        videoURL: videoURL,
                        duration: safeDuration,
                        selectedTime: $selectedTime,
                        onScrub: { newValue in
                            scheduleFrameExtraction(at: newValue)
                        }
                    )

                    HStack(spacing: 8) {
                        Button("-0.5s") { stepTime(by: -0.5) }
                        Button("-1 frame") { stepTime(by: -1.0 / 30.0) }
                        Spacer()
                        Button("+1 frame") { stepTime(by: 1.0 / 30.0) }
                        Button("+0.5s") { stepTime(by: 0.5) }
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        Task { await captureHDFrame() }
                    } label: {
                        HStack(spacing: 6) {
                            if isCapturingHD {
                                ProgressView()
                            } else {
                                Image(systemName: "camera.aperture")
                            }
                            Text(isCapturingHD ? "Đang chụp ảnh gốc HD..." : "Chụp ảnh gốc HD (Lưu Photos)")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isCapturingHD || rawFrameImage == nil)
                }
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // AI Sticker Style Options
            VStack(alignment: .leading, spacing: 12) {
                Label("Tuỳ chỉnh Sticker AI", systemImage: "wand.and.stars")
                    .font(.headline)

                MediaTransformControlsView(transform: $style.transform)
                    .onChange(of: style.transform) { _, _ in
                        style.selectedInstanceIDs.removeAll()
                        rebuildPreviewImage()
                        scheduleSubjectDetection()
                    }

                HStack(spacing: 8) {
                    Text("Nghiêng: \(Int(style.tiltDegrees.rounded()))°")
                        .font(.subheadline)
                        .frame(width: 96, alignment: .leading)
                    Slider(value: $style.tiltDegrees, in: -30...30, step: 1)
                    if abs(style.tiltDegrees) > 0.2 {
                        Button("0°") {
                            withAnimation(.easeOut(duration: 0.15)) {
                                style.tiltDegrees = 0
                            }
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                Divider()

                Toggle("Tách nền AI tự động (On-Device Vision)", isOn: $style.removeBackground)
                    .font(.subheadline)
                    .onChange(of: style.removeBackground) { _, enabled in
                        if enabled {
                            scheduleSubjectDetection()
                        }
                    }

                MediaCropPresetStripView(selectedPreset: $style.cropPreset)
                    .onChange(of: style.cropPreset) { _, _ in
                        style.selectedInstanceIDs.removeAll()
                        rebuildPreviewImage()
                        scheduleSubjectDetection()
                    }

                MediaFilterStripView(selectedFilter: $style.colorFilter)
                    .onChange(of: style.colorFilter) { _, _ in
                        rebuildPreviewImage()
                    }

                HStack {
                    Text("Độ dày viền: \(Int(style.borderWidth))px")
                        .font(.subheadline)
                        .frame(width: 120, alignment: .leading)
                    Slider(value: $style.borderWidth, in: 0...24, step: 1)
                }

                if style.borderWidth > 0 {
                    HStack(spacing: 10) {
                        Text("Màu viền")
                            .font(.subheadline)
                        Spacer()
                        ForEach(StickerBorderColor.allCases) { colorOption in
                            Button {
                                style.borderColor = colorOption
                            } label: {
                                Circle()
                                    .fill(Color(uiColor: colorOption.uiColor))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                style.borderColor == colorOption ? Color.accentColor : Color.gray.opacity(0.5),
                                                lineWidth: style.borderColor == colorOption ? 3 : 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(colorOption.rawValue)
                        }
                    }
                }

                if style.removeBackground {
                    Toggle("Đổ bóng nhẹ cho nổi bật", isOn: $style.addShadow)
                        .font(.subheadline)
                }

                MemeCaptionControlsView(caption: $style.caption)
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Generate Sticker CTA
            Button {
                Task { await generateSticker() }
            } label: {
                HStack {
                    if isProcessingSticker {
                        ProgressView()
                            .tint(.white)
                        Text("AI đang tách nền trên iPhone...")
                    } else {
                        Image(systemName: "person.and.background.dotted")
                        Text(style.removeBackground ? "Tách nền AI & Tạo Sticker" : "Tạo Sticker từ ảnh")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isProcessingSticker || activeSourceImage == nil)

            // Sticker Result Preview & Messenger Actions
            if let stickerResult {
                VStack(spacing: 12) {
                    HStack {
                        Label("Sticker 512×512 PNG trong suốt", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(MediaExportHelper.formatByteCount(stickerResult.pngData.count))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    ZStack {
                        CheckerboardBackground(squareSize: 12)
                        Image(uiImage: stickerResult.image)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    }
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )

                    Button {
                        MediaExportHelper.copyStickerPNGToPasteboard(stickerResult.pngData)
                        onToast("Đã copy Sticker trong suốt! Dán thẳng vào Messenger / Zalo / iMessage")
                    } label: {
                        Label("Copy Sticker (Dán vào Messenger)", systemImage: "doc.on.clipboard.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 10) {
                        Button {
                            shareItems = [stickerResult.fileURL]
                            showingShareSheet = true
                        } label: {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            Task {
                                do {
                                    try await MediaExportHelper.saveFileToPhotos(stickerResult.fileURL)
                                    onToast("Đã lưu Sticker PNG vào Ảnh! Nhấn giữ trong Ảnh để thêm vào bàn phím iOS")
                                } catch {
                                    onError(error.localizedDescription)
                                }
                            }
                        } label: {
                            Label("Lưu vào Ảnh", systemImage: "photo.badge.arrow.down")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                    }

                    if savedToVault {
                        Label("Đã lưu trong Kho Meme", systemImage: "tray.full.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            if saveStickerToVault(stickerResult) {
                                onToast("Đã lưu Sticker vào Kho Meme!")
                            }
                        } label: {
                            Label("Lưu vào Kho Meme", systemImage: "tray.and.arrow.down.fill")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }

                    Text("Mẹo iMessage/Bàn phím iOS: Lưu vào Ảnh → mở ảnh → nhấn giữ chủ thể → chọn \"Thêm nhãn dán\" để dùng mọi lúc trên bàn phím iPhone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .onAppear {
            if directImage == nil, videoURL != nil {
                selectedTime = min(safeDuration * 0.2, 1.0)
                scheduleFrameExtraction(at: selectedTime)
            } else if directImage != nil {
                rebuildPreviewImage()
                scheduleSubjectDetection()
            }
        }
        .onChange(of: videoURL) { _, newURL in
            stickerResult = nil
            savedToVault = false
            detectionResult = nil
            previewImageCache = nil
            style.selectedInstanceIDs.removeAll()
            style.transform.reset()
            style.tiltDegrees = 0
            if directImage == nil, newURL != nil {
                selectedTime = min(safeDuration * 0.2, 1.0)
                scheduleFrameExtraction(at: selectedTime)
            }
        }
        .onChange(of: directImage) { _, _ in
            stickerResult = nil
            savedToVault = false
            previewImageCache = nil
            style.selectedInstanceIDs.removeAll()
            style.transform.reset()
            style.tiltDegrees = 0
            rebuildPreviewImage()
            scheduleSubjectDetection()
        }
        .onDisappear {
            frameExtractTask?.cancel()
            detectionTask?.cancel()
            previewTask?.cancel()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareSheetPresenter(items: shareItems)
        }
    }

    private func subjectChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.16),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func toggleInstance(_ id: Int) {
        if style.selectedInstanceIDs.contains(id) {
            style.selectedInstanceIDs.remove(id)
        } else {
            style.selectedInstanceIDs.insert(id)
        }
    }

    private func handleSubjectTap(at location: CGPoint, imageRect: CGRect) {
        guard style.removeBackground,
              abs(style.tiltDegrees) <= 0.2,
              let detectionResult,
              detectionResult.instances.count > 1,
              imageRect.width > 1,
              imageRect.height > 1 else {
            return
        }
        let nx = location.x / imageRect.width
        let ny = location.y / imageRect.height
        if let hitID = detectionResult.instanceID(atNormalizedPoint: CGPoint(x: nx, y: ny)) {
            toggleInstance(hitID)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func fitRect(for imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        return AIStickerProcessor.aspectFitRect(
            for: imageSize,
            in: CGRect(origin: .zero, size: containerSize)
        )
    }

    private func stepTime(by delta: Double) {
        let next = max(0, min(safeDuration, selectedTime + delta))
        selectedTime = next
        scheduleFrameExtraction(at: next)
    }

    private func rebuildPreviewImage() {
        previewTask?.cancel()
        guard let source = activeSourceImage else {
            previewImageCache = nil
            return
        }
        let transform = style.transform
        let crop = style.cropPreset
        let filter = style.colorFilter

        previewTask = Task {
            let rendered = await Task.detached(priority: .userInitiated) { () -> UIImage in
                let upright = AIStickerProcessor.normalizeOrientation(source)
                guard let rawCG = upright.cgImage else { return upright }
                let transformedCG = transform.apply(to: rawCG)
                let croppedCG = crop.apply(to: transformedCG)
                let filteredCG = filter.apply(to: croppedCG)
                return UIImage(cgImage: filteredCG)
            }.value

            guard !Task.isCancelled else { return }
            previewImageCache = rendered
        }
    }

    private func scheduleFrameExtraction(at seconds: Double) {
        guard let videoURL else { return }
        frameExtractTask?.cancel()
        frameExtractTask = Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            isLoadingFrame = true
            defer { isLoadingFrame = false }

            do {
                let frame = try await AIStickerProcessor.extractFrame(from: videoURL, at: seconds)
                guard !Task.isCancelled else { return }
                rawFrameImage = frame
                style.selectedInstanceIDs.removeAll()
                rebuildPreviewImage()
                scheduleSubjectDetection()
            } catch {
                if !Task.isCancelled {
                    onError(error.localizedDescription)
                }
            }
        }
    }

    private func scheduleSubjectDetection() {
        guard style.removeBackground, let image = activeSourceImage else {
            detectionResult = nil
            return
        }
        detectionTask?.cancel()
        let currentTransform = style.transform
        let currentCrop = style.cropPreset
        detectionTask = Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            isDetectingSubjects = true
            defer { isDetectingSubjects = false }

            if let result = try? await AIStickerProcessor.detectSubjects(
                in: image,
                transform: currentTransform,
                cropPreset: currentCrop
            ), !Task.isCancelled {
                detectionResult = result
            }
        }
    }

    private func captureHDFrame() async {
        guard let videoURL else { return }
        isCapturingHD = true
        defer { isCapturingHD = false }

        do {
            let captured = try await AIStickerProcessor.extractHDFrame(
                from: videoURL,
                at: selectedTime,
                transform: style.transform,
                colorFilter: style.colorFilter
            )
            try await MediaExportHelper.saveFileToPhotos(captured.fileURL, isVideo: false)
            if appState.autoSaveToVault {
                vaultStore.saveFile(
                    from: captured.fileURL,
                    kind: .frame,
                    title: appState.videoTitle.isEmpty ? "Ảnh HD TikKit" : appState.videoTitle,
                    subtitle: "\(Int(captured.image.size.width))×\(Int(captured.image.size.height))",
                    preferredExtension: "png"
                )
            }
            let w = Int(captured.image.size.width)
            let h = Int(captured.image.size.height)
            onToast("Đã lưu ảnh gốc HD (\(w)×\(h)) vào Ảnh!")
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func generateSticker() async {
        guard let activeSourceImage else { return }
        isProcessingSticker = true
        savedToVault = false
        defer { isProcessingSticker = false }

        do {
            let result = try await AIStickerProcessor.generateSticker(from: activeSourceImage, style: style)
            stickerResult = result
            if appState.autoSaveToVault {
                savedToVault = saveStickerToVault(result)
            }
            onToast("Tạo xong Sticker PNG trong suốt!")
        } catch {
            onError(error.localizedDescription)
        }
    }

    @discardableResult
    private func saveStickerToVault(_ result: GeneratedStickerResult) -> Bool {
        let captionTitle = !style.caption.trimmedText.isEmpty
            ? style.caption.trimmedText
            : style.caption.trimmedTopText
        let title = captionTitle.isEmpty
            ? (directImage != nil
               ? (appState.stickerSourceLabel.isEmpty ? "Sticker Ảnh" : appState.stickerSourceLabel)
               : (appState.videoTitle.isEmpty ? "Sticker AI" : appState.videoTitle))
            : captionTitle
        let subtitle = style.removeBackground ? "512×512 AI Cutout" : "512×512 Bo góc"
        let item = vaultStore.saveFile(
            from: result.fileURL,
            kind: .sticker,
            title: title,
            subtitle: subtitle,
            preferredExtension: "png"
        )
        if item != nil {
            savedToVault = true
            return true
        }
        return false
    }
}
