import AVFoundation
import AVKit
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
            // Video Preview Player
            if let player {
                VideoPlayer(player: player)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
            }

            // Trim Controls
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Cắt đoạn làm GIF", systemImage: "scissors")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.1fs – %.1fs (%.1fs)", config.startTime, config.endTime, max(0, config.endTime - config.startTime)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 8) {
                    HStack {
                        Text("Bắt đầu")
                            .font(.caption)
                            .frame(width: 56, alignment: .leading)
                        Slider(value: Binding(
                            get: { config.startTime },
                            set: { newValue in
                                config.startTime = min(newValue, max(0, config.endTime - 0.3))
                                seekPlayer(to: config.startTime)
                            }
                        ), in: 0...max(0.3, safeDuration - 0.3))
                    }

                    HStack {
                        Text("Kết thúc")
                            .font(.caption)
                            .frame(width: 56, alignment: .leading)
                        Slider(value: Binding(
                            get: { config.endTime },
                            set: { newValue in
                                let maxLen = config.removeBackground ? 4.0 : 12.0
                                let maxEnd = min(safeDuration, config.startTime + maxLen)
                                config.endTime = max(config.startTime + 0.3, min(newValue, maxEnd))
                                seekPlayer(to: config.endTime)
                            }
                        ), in: 0.3...safeDuration)
                    }
                }

                // Quick duration presets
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
                        Label("Xem đoạn", systemImage: "play.fill")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // GIF Settings
            VStack(alignment: .leading, spacing: 12) {
                Label("Tuỳ chỉnh GIF", systemImage: "slider.horizontal.3")
                    .font(.headline)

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

                        Text("Tối ưu nhất với đoạn 1–3 giây, 10–12 FPS (tối đa 48 frames để AI tách nền mượt trên iPhone).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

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

                Toggle("Hiệu ứng Boomerang (lặp đi-lùi)", isOn: $config.boomerang)
                    .font(.subheadline)

                HStack(spacing: 8) {
                    TextField("Thêm chữ meme lên GIF (tuỳ chọn)...", text: $config.captionText)
                        .textFieldStyle(.roundedBorder)
                    Picker("Vị trí", selection: $config.captionAtTop) {
                        Text("Dưới").tag(false)
                        Text("Trên").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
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
                            Text(config.removeBackground ? "Tạo Sticker động không nền" : "Tạo \(config.outputFormat.rawValue) ngay")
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

            // Exported GIF Preview & Messenger Actions
            if let exportedGIF {
                VStack(spacing: 12) {
                    HStack {
                        Label(
                            exportedGIF.hasTransparency ? "Sticker động không nền sẵn sàng" : "GIF đã sẵn sàng",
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
                        MediaExportHelper.copyGIFToPasteboard(exportedGIF.data)
                        onToast("Đã copy GIF! Mở Messenger/Zalo rồi bấm Dán (Paste)")
                    } label: {
                        Label("Copy GIF (Dán thẳng vào Messenger)", systemImage: "doc.on.clipboard.fill")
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
                                    onToast("Đã lưu GIF động vào Thư viện ảnh!")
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
                                onToast("Đã lưu GIF vào Kho Meme!")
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
            setupPlayer()
        }
        .onDisappear {
            cancelExport(showToast: false)
            removeTimeObserver()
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
        let newPlayer = AVPlayer(url: videoURL)
        player = newPlayer
        config.startTime = 0
        config.endTime = min(safeDuration, 3.0)
        seekPlayer(to: 0)

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            guard isLoopingRange else { return }
            let seconds = CMTimeGetSeconds(time)
            if seconds >= config.endTime || seconds < config.startTime - 0.15 {
                let target = CMTime(seconds: config.startTime, preferredTimescale: 600)
                newPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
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
    }

    private func previewSelectedRange() {
        isLoopingRange = true
        seekPlayer(to: config.startTime)
        player?.play()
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
        let title = config.captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (appState.videoTitle.isEmpty ? "GIF TikKit" : appState.videoTitle)
            : config.captionText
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
