import AVFoundation
import SwiftUI

struct GIFStudioView: View {
    let videoURL: URL
    let duration: Double
    let onToast: (String) -> Void
    let onError: (String) -> Void

    @Environment(AppState.self) private var appState
    @Environment(VaultStore.self) private var vaultStore

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var isLoopingRange = false
    @State private var isPlaying = false
    @State private var playheadTime: Double = 0
    @State private var config = GIFExportConfig()
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var exportedGIF: GIFExportResult?
    @State private var savedToVault = false
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private var safeDuration: Double {
        max(0.5, duration)
    }

    var body: some View {
        VStack(spacing: 16) {
            // Video Preview Player with live rotate/flip/filter and upright draggable caption overlay
            if let player {
                ZStack {
                    TransformableVideoPreviewView(
                        player: player,
                        transform: config.transform,
                        colorFilter: config.colorFilter,
                        isPlaying: isPlaying,
                        onTogglePlay: togglePlayPause
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    GeometryReader { geo in
                        DraggableCaptionOverlay(
                            caption: $config.caption,
                            containerSize: geo.size
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .frame(height: 280)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
            }

            // Trim Controls with visual Filmstrip
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Cắt đoạn làm \(config.outputFormat.rawValue)", systemImage: "scissors")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.1fs – %.1fs (%.1fs)", config.startTime, config.endTime, max(0, config.endTime - config.startTime)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                FilmstripRangeTrimmerView(
                    videoURL: videoURL,
                    duration: safeDuration,
                    startTime: $config.startTime,
                    endTime: $config.endTime,
                    minDuration: 0.3,
                    maxDuration: config.removeBackground ? 4.0 : 12.0,
                    playheadTime: isPlaying ? playheadTime : nil,
                    onSeek: { seconds in
                        isLoopingRange = false
                        isPlaying = false
                        player?.pause()
                        seekPlayer(to: seconds)
                    }
                )

                HStack(spacing: 8) {
                    Text("Nhanh:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(config.removeBackground ? [1.0, 2.0, 3.0, 4.0] : [2.0, 3.0, 5.0, 8.0], id: \.self) { len in
                        Button("+\(Int(len))s") {
                            config.endTime = min(safeDuration, config.startTime + len)
                            previewSelectedRange()
                        }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    Spacer()
                    Button {
                        previewSelectedRange()
                    } label: {
                        Label("Xem lặp", systemImage: "repeat")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // GIF / APNG Settings
            VStack(alignment: .leading, spacing: 12) {
                Label("Tuỳ chỉnh ảnh động", systemImage: "slider.horizontal.3")
                    .font(.headline)

                MediaTransformControlsView(transform: $config.transform)

                Divider()

                HStack {
                    Text("Định dạng")
                        .font(.subheadline)
                    Spacer()
                    Picker("Format", selection: $config.outputFormat) {
                        Text("GIF").tag(AnimatedOutputFormat.gif)
                        Text("APNG Siêu nét").tag(AnimatedOutputFormat.apng)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 230)
                }

                Toggle("Tách nền AI từng frame (Sticker động)", isOn: $config.removeBackground)
                    .font(.subheadline.weight(.semibold))
                    .onChange(of: config.removeBackground) { _, enabled in
                        if enabled {
                            if config.endTime - config.startTime > 4.0 {
                                config.endTime = min(safeDuration, config.startTime + 3.0)
                            }
                            if config.fps > 15 { config.fps = 12 }
                            if config.maxDimension > 480 { config.maxDimension = 480 }
                        }
                    }

                if config.removeBackground {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Viền sticker: \(Int(config.cutoutBorderWidth))px")
                                .font(.caption)
                                .frame(width: 112, alignment: .leading)
                            Slider(value: $config.cutoutBorderWidth, in: 0...16, step: 1)
                        }

                        if config.cutoutBorderWidth > 0 {
                            HStack(spacing: 10) {
                                Text("Màu viền")
                                    .font(.caption)
                                Spacer()
                                ForEach(StickerBorderColor.allCases) { colorOption in
                                    Button {
                                        config.cutoutBorderColor = colorOption
                                    } label: {
                                        Circle()
                                            .fill(Color(uiColor: colorOption.uiColor))
                                            .frame(width: 24, height: 24)
                                            .overlay(
                                                Circle()
                                                    .stroke(
                                                        config.cutoutBorderColor == colorOption ? Color.accentColor : Color.gray.opacity(0.5),
                                                        lineWidth: config.cutoutBorderColor == colorOption ? 3 : 1
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(colorOption.rawValue)
                                }
                            }
                        }

                        Text("Mẹo: Chọn **APNG Siêu nét** khi tách nền để giữ viền trong suốt 8-bit mượt, không bị răng cưa như GIF 256 màu.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                MediaCropPresetStripView(selectedPreset: $config.cropPreset)

                MediaFilterStripView(selectedFilter: $config.colorFilter)

                HStack {
                    Text("FPS")
                        .font(.subheadline)
                    Spacer()
                    Picker("FPS", selection: $config.fps) {
                        Text("10").tag(10)
                        Text("12").tag(12)
                        Text("15").tag(15)
                        if !config.removeBackground {
                            Text("20").tag(20)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 220)
                }

                HStack {
                    Text("Độ nét")
                        .font(.subheadline)
                    Spacer()
                    Picker("Size", selection: $config.maxDimension) {
                        Text("Nhẹ 320p").tag(CGFloat(320))
                        Text("Vừa 480p").tag(CGFloat(480))
                        if !config.removeBackground {
                            Text("Nét 640p").tag(CGFloat(640))
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                }

                HStack {
                    Text("Giới hạn")
                        .font(.subheadline)
                    Spacer()
                    Picker("Limit", selection: $config.sizeLimit) {
                        ForEach(GIFFileSizeLimit.allCases) { limit in
                            Text(limit.displayName).tag(limit)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 230)
                }

                HStack {
                    Text("Tốc độ")
                        .font(.subheadline)
                    Spacer()
                    Picker("Speed", selection: $config.speed) {
                        Text("0.5x").tag(0.5)
                        Text("1x").tag(1.0)
                        Text("1.5x").tag(1.5)
                        Text("2x").tag(2.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 220)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hiệu ứng phát")
                        .font(.subheadline)
                    Picker("Chế độ phát", selection: $config.playbackMode) {
                        ForEach(GIFPlaybackMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                MemeCaptionControlsView(caption: $config.caption)
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Export CTA
            HStack(spacing: 10) {
                Button {
                    startExportGIF()
                } label: {
                    HStack {
                        if isExporting {
                            ProgressView()
                                .tint(.white)
                            Text(config.removeBackground
                                 ? "AI đang tách nền... \(Int(exportProgress * 100))%"
                                 : "Đang xuất \(config.outputFormat.rawValue)... \(Int(exportProgress * 100))%")
                        } else {
                            Image(systemName: config.removeBackground ? "wand.and.stars" : "sparkles.rectangle.stack.fill")
                            Text(config.removeBackground ? "Tạo Sticker động (\(config.outputFormat.rawValue))" : "Tạo \(config.outputFormat.rawValue) ngay")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting)

                if isExporting {
                    Button("Huỷ", role: .destructive) {
                        cancelExport()
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                }
            }

            if isExporting {
                ProgressView(value: exportProgress)
                    .tint(.accentColor)
            }

            // Exported Preview & Messenger Actions
            if let exportedGIF {
                let formatLabel = exportedGIF.outputFormat.rawValue
                VStack(spacing: 12) {
                    HStack {
                        Label(
                            exportedGIF.hasTransparency ? "Sticker động \(formatLabel) sẵn sàng" : "\(formatLabel) đã sẵn sàng",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.headline)
                        .foregroundStyle(.green)
                        Spacer()
                        Text("\(MediaExportHelper.formatByteCount(exportedGIF.fileSizeBytes)) • \(exportedGIF.frameCount)f")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    ZStack {
                        if exportedGIF.hasTransparency {
                            CheckerboardBackground(squareSize: 12)
                        } else {
                            Color.black.opacity(0.25)
                        }
                        AnimatedGIFView(gifData: exportedGIF.data)
                            .padding(exportedGIF.hasTransparency ? 8 : 0)
                    }
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        if exportedGIF.outputFormat == .apng {
                            MediaExportHelper.copyStickerPNGToPasteboard(exportedGIF.data)
                            onToast("Đã copy APNG! Dán vào iMessage / Telegram / Zalo")
                        } else {
                            MediaExportHelper.copyGIFToPasteboard(exportedGIF.data)
                            onToast("Đã copy GIF! Mở Messenger/Zalo rồi bấm Dán (Paste)")
                        }
                    } label: {
                        Label("Copy \(formatLabel) (Dán vào chat)", systemImage: "doc.on.clipboard.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 10) {
                        Button {
                            shareItems = [exportedGIF.fileURL]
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
                                    try await MediaExportHelper.saveFileToPhotos(exportedGIF.fileURL)
                                    onToast("Đã lưu \(formatLabel) vào Thư viện ảnh!")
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
                            if saveGIFToVault(exportedGIF) {
                                onToast("Đã lưu \(formatLabel) vào Kho Meme!")
                            }
                        } label: {
                            Label("Lưu vào Kho Meme", systemImage: "tray.and.arrow.down.fill")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .onAppear {
            setupPlayer()
        }
        .onChange(of: videoURL) { _, _ in
            exportedGIF = nil
            savedToVault = false
            config.transform.reset()
            setupPlayer()
        }
        .onDisappear {
            cancelExport(showToast: false)
            removeTimeObserver()
            isPlaying = false
            player?.pause()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareSheetPresenter(items: shareItems)
        }
    }

    private func setupPlayer() {
        removeTimeObserver()
        player?.pause()
        isLoopingRange = false
        isPlaying = false
        let newPlayer = AVPlayer(url: videoURL)
        player = newPlayer
        config.startTime = 0
        config.endTime = min(safeDuration, 3.0)
        playheadTime = 0
        seekPlayer(to: 0)

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let seconds = CMTimeGetSeconds(time)
            if seconds.isFinite {
                playheadTime = seconds
            }
            guard isLoopingRange else { return }
            if seconds >= config.endTime || seconds < config.startTime - 0.15 {
                let target = CMTime(seconds: config.startTime, preferredTimescale: 600)
                newPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                if isPlaying {
                    newPlayer.rate = Float(config.speed)
                }
            }
        }
    }

    private func removeTimeObserver() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
    }

    private func seekPlayer(to seconds: Double) {
        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        player?.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        playheadTime = seconds
    }

    private func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            isLoopingRange = false
            isPlaying = false
            player.pause()
        } else {
            previewSelectedRange()
        }
    }

    private func previewSelectedRange() {
        isLoopingRange = true
        isPlaying = true
        seekPlayer(to: config.startTime)
        player?.rate = Float(config.speed)
    }

    private func startExportGIF() {
        exportTask?.cancel()
        exportTask = Task {
            await generateGIF()
        }
    }

    private func cancelExport(showToast: Bool = true) {
        let wasRunning = isExporting
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
        if showToast && wasRunning {
            onToast("Đã huỷ xuất \(config.outputFormat.rawValue)")
        }
    }

    private func generateGIF() async {
        isLoopingRange = false
        isPlaying = false
        player?.pause()
        isExporting = true
        exportProgress = 0
        savedToVault = false
        defer {
            isExporting = false
            exportTask = nil
        }

        do {
            let result = try await GIFExporter.export(videoURL: videoURL, config: config) { progress in
                Task { @MainActor in
                    exportProgress = progress
                }
            }
            try Task.checkCancellation()
            exportedGIF = result
            if appState.autoSaveToVault {
                savedToVault = saveGIFToVault(result)
            }
            onToast("Tạo xong \(result.outputFormat.rawValue) (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
        } catch is CancellationError {
            return
        } catch {
            onError(error.localizedDescription)
        }
    }

    @discardableResult
    private func saveGIFToVault(_ result: GIFExportResult) -> Bool {
        let captionTitle = !config.caption.trimmedText.isEmpty
            ? config.caption.trimmedText
            : config.caption.trimmedTopText
        let title = captionTitle.isEmpty
            ? (appState.videoTitle.isEmpty ? "GIF TikKit" : appState.videoTitle)
            : captionTitle
        let subtitle: String
        if result.outputFormat == .apng {
            subtitle = result.hasTransparency ? "APNG Sticker động • \(result.frameCount)f" : "APNG • \(result.frameCount)f"
        } else {
            subtitle = result.hasTransparency ? "Sticker động • \(result.frameCount)f" : "GIF • \(result.frameCount)f"
        }
        let item = vaultStore.saveFile(
            from: result.fileURL,
            kind: .gif,
            title: title,
            subtitle: subtitle,
            preferredExtension: result.outputFormat.fileExtension
        )
        if item != nil {
            savedToVault = true
            return true
        }
        return false
    }
}
