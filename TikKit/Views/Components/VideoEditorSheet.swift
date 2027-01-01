import AVFoundation
import SwiftUI

struct VideoEditorSheet: View {
    let videoURL: URL
    let duration: Double
    let title: String
    let onApplyToStudio: (URL) -> Void
    let onToast: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var isPlaying = false
    @State private var playheadTime: Double = 0
    @State private var config = VideoTransformConfig()

    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var exportedResult: VideoTransformResult?
    @State private var errorMessage: String?
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private var safeDuration: Double {
        max(0.5, duration)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Live transformable video preview
                    if let player {
                        TransformableVideoPreviewView(
                            player: player,
                            transform: config.transform,
                            colorFilter: config.colorFilter,
                            isMuted: config.muteAudio,
                            isPlaying: isPlaying,
                            onTogglePlay: togglePlayback
                        )
                        .frame(height: 270)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        )
                    }

                    // Trim controls
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Cắt đoạn video", systemImage: "scissors")
                                .font(.headline)
                            Spacer()
                            Text(
                                String(
                                    format: "%.1fs – %.1fs (%.1fs)",
                                    config.startTime,
                                    config.endTime,
                                    max(0, config.endTime - config.startTime)
                                )
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }

                        FilmstripRangeTrimmerView(
                            videoURL: videoURL,
                            duration: safeDuration,
                            startTime: $config.startTime,
                            endTime: $config.endTime,
                            minDuration: 0.3,
                            maxDuration: safeDuration,
                            playheadTime: isPlaying ? playheadTime : nil,
                            onSeek: { seconds in
                                pausePlayer()
                                seekPlayer(to: seconds)
                            }
                        )
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Rotate, Flip, Filter, Speed & Audio controls
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Xoay, Lật & Hiệu ứng", systemImage: "crop.rotate")
                            .font(.headline)

                        MediaTransformControlsView(transform: $config.transform)

                        Divider()

                        MediaFilterStripView(selectedFilter: $config.colorFilter)

                        Divider()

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
                        .onChange(of: config.speed) { _, newSpeed in
                            if isPlaying {
                                player?.rate = Float(newSpeed)
                            }
                        }

                        Toggle("Tắt âm thanh (Mute)", isOn: $config.muteAudio)
                            .font(.subheadline)
                            .onChange(of: config.muteAudio) { _, muted in
                                player?.isMuted = muted
                            }
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Export CTA
                    HStack(spacing: 10) {
                        Button {
                            startExport()
                        } label: {
                            HStack(spacing: 8) {
                                if isExporting {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Đang xuất MP4... \(Int(exportProgress * 100))%")
                                } else {
                                    Image(systemName: "film.fill")
                                    Text("Xuất Video MP4")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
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

                    // Result Actions
                    if let exportedResult {
                        VStack(spacing: 10) {
                            HStack {
                                Label("Video MP4 đã sẵn sàng", systemImage: "checkmark.circle.fill")
                                    .font(.headline)
                                    .foregroundStyle(.green)
                                Spacer()
                                Text(
                                    "\(Int(exportedResult.dimensions.width))×\(Int(exportedResult.dimensions.height)) • \(MediaExportHelper.formatByteCount(exportedResult.fileSizeBytes))"
                                )
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task {
                                        do {
                                            try await MediaExportHelper.saveFileToPhotos(exportedResult.fileURL, isVideo: true)
                                            onToast("Đã lưu Video đã xoay/chỉnh sửa vào Ảnh!")
                                        } catch {
                                            errorMessage = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    Label("Lưu vào Ảnh", systemImage: "photo.badge.arrow.down")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    shareItems = [exportedResult.fileURL]
                                    showingShareSheet = true
                                } label: {
                                    Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.bordered)
                            }

                            Button {
                                onApplyToStudio(exportedResult.fileURL)
                                dismiss()
                            } label: {
                                Label("Dùng video này trong Studio (GIF / Sticker)", systemImage: "sparkles")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .navigationTitle("Chỉnh sửa & Xoay Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if config.hasAnyEdit || config.startTime > 0.05 || config.endTime < safeDuration - 0.05 {
                        Button("Đặt lại") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                config = VideoTransformConfig(startTime: 0, endTime: safeDuration)
                                player?.isMuted = false
                                exportedResult = nil
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }
            .onAppear {
                setupPlayer()
            }
            .onDisappear {
                exportTask?.cancel()
                removeTimeObserver()
                player?.pause()
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: shareItems)
            }
        }
    }

    private func setupPlayer() {
        removeTimeObserver()
        let newPlayer = AVPlayer(url: videoURL)
        player = newPlayer
        config.startTime = 0
        config.endTime = safeDuration
        playheadTime = 0
        seekPlayer(to: 0)

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let seconds = CMTimeGetSeconds(time)
            if seconds.isFinite {
                playheadTime = seconds
            }
            guard isPlaying else { return }
            if seconds >= config.endTime || seconds < config.startTime - 0.15 {
                let target = CMTime(seconds: config.startTime, preferredTimescale: 600)
                newPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                newPlayer.rate = Float(config.speed)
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

    private func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            pausePlayer()
        } else {
            if playheadTime < config.startTime || playheadTime >= config.endTime - 0.05 {
                seekPlayer(to: config.startTime)
            }
            player.isMuted = config.muteAudio
            player.rate = Float(config.speed)
            isPlaying = true
        }
    }

    private func pausePlayer() {
        player?.pause()
        isPlaying = false
    }

    private func startExport() {
        pausePlayer()
        errorMessage = nil
        exportedResult = nil
        isExporting = true
        exportProgress = 0

        let snapshot = config
        exportTask?.cancel()
        exportTask = Task {
            defer {
                isExporting = false
                exportTask = nil
            }
            do {
                let result = try await VideoTransformService.export(videoURL: videoURL, config: snapshot) { progress in
                    Task { @MainActor in
                        exportProgress = progress
                    }
                }
                try Task.checkCancellation()
                exportedResult = result
                onToast("Xuất xong Video MP4 (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
        onToast("Đã huỷ xuất video")
    }
}
