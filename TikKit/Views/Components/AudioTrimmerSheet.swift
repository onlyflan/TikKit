import AVFoundation
import SwiftUI

struct AudioTrimmerSheet: View {
    let sourceURL: URL
    let title: String
    let author: String
    let autoSaveToVault: Bool
    let onToast: (String) -> Void

    @EnvironmentObject private var vaultStore: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var duration: Double = 0
    @State private var startTime: Double = 0
    @State private var endTime: Double = 30
    @State private var isLoadingDuration = true

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var endObserver: NSObjectProtocol?
    @State private var stopTimer: Task<Void, Never>?

    @State private var isTrimming = false
    @State private var trimmedResult: ExportedAudioResult?
    @State private var savedToVault = false
    @State private var errorMessage: String?

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private var safeDuration: Double {
        max(1.0, duration)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if isLoadingDuration {
                        ProgressView("Đang đọc thời lượng âm thanh...")
                            .padding(.top, 40)
                    } else if duration <= 0.5 {
                        ContentUnavailableView(
                            "Không đọc được âm thanh",
                            systemImage: "waveform.slash",
                            description: Text("Tệp này quá ngắn hoặc không chứa kênh âm thanh hợp lệ.")
                        )
                    } else {
                        trimCard
                        exportButton

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let trimmedResult {
                            resultCard(trimmedResult)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Cắt MP3 / Nhạc chuông")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        stopPlayback()
                        dismiss()
                    }
                }
            }
            .task {
                let dur = await AudioExportService.loadDuration(of: sourceURL)
                duration = dur
                startTime = 0
                endTime = min(dur, 30.0)
                isLoadingDuration = false
            }
            .onDisappear {
                stopPlayback()
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: shareItems)
            }
        }
    }

    private var trimCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.isEmpty ? "Âm thanh TikTok" : title)
                    .font(.headline)
                    .lineLimit(2)
                Text("\(author) • Tổng \(formatTime(duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Label("Đoạn đã chọn", systemImage: "waveform")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(formatTime(startTime)) – \(formatTime(endTime)) (\(formatTime(max(0, endTime - startTime))))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tint)
            }

            VStack(spacing: 10) {
                HStack {
                    Text("Bắt đầu")
                        .font(.caption)
                        .frame(width: 56, alignment: .leading)
                    Slider(value: Binding(
                        get: { startTime },
                        set: { newValue in
                            startTime = min(newValue, max(0, endTime - 0.5))
                            stopPlayback()
                        }
                    ), in: 0...max(0.5, safeDuration - 0.5))
                }

                HStack {
                    Text("Kết thúc")
                        .font(.caption)
                        .frame(width: 56, alignment: .leading)
                    Slider(value: Binding(
                        get: { endTime },
                        set: { newValue in
                            endTime = max(startTime + 0.5, min(newValue, safeDuration))
                            stopPlayback()
                        }
                    ), in: 0.5...safeDuration)
                }
            }

            HStack(spacing: 8) {
                Button("15s") {
                    endTime = min(safeDuration, startTime + 15.0)
                    stopPlayback()
                }
                Button("30s (Chuông)") {
                    endTime = min(safeDuration, startTime + 30.0)
                    stopPlayback()
                }
                Button("Toàn bộ") {
                    startTime = 0
                    endTime = safeDuration
                    stopPlayback()
                }
            }
            .font(.caption.bold())
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                togglePreview()
            } label: {
                Label(
                    isPlaying ? "Dừng nghe thử" : "Nghe thử đoạn đã chọn",
                    systemImage: isPlaying ? "stop.fill" : "play.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var exportButton: some View {
        Button {
            Task { await performTrim() }
        } label: {
            HStack {
                if isTrimming {
                    ProgressView()
                        .tint(.white)
                    Text("Đang cắt & xuất M4A...")
                } else {
                    Image(systemName: "scissors")
                    Text("Xuất đoạn âm thanh (.m4a)")
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isTrimming)
    }

    private func resultCard(_ result: ExportedAudioResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Đã cắt xong (\(result.formatLabel))", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                Spacer()
                Text(MediaExportHelper.formatByteCount(result.fileSizeBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                shareItems = [result.fileURL]
                showingShareSheet = true
            } label: {
                Label("Lưu vào Tệp / Mở GarageBand", systemImage: "square.and.arrow.up.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)

            if !savedToVault {
                Button {
                    if vaultStore.saveFile(
                        from: result.fileURL,
                        kind: .audio,
                        title: result.displayTitle,
                        subtitle: "\(formatTime(endTime - startTime)) • \(result.formatLabel)",
                        preferredExtension: "m4a"
                    ) != nil {
                        savedToVault = true
                        onToast("Đã lưu đoạn âm thanh vào Kho Meme!")
                    }
                } label: {
                    Label("Lưu vào Kho Meme", systemImage: "tray.and.arrow.down.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            } else {
                Label("Đã lưu trong Kho Meme", systemImage: "tray.full.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
            }

            Text("Mẹo làm nhạc chuông iPhone (đoạn ≤ 30s): Bấm \"Lưu vào Tệp\" → mở app **GarageBand** → kéo file `.m4a` vào dự án mới → giữ file dự án chọn **Chia sẻ → Nhạc chuông**.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func togglePreview() {
        if isPlaying {
            stopPlayback()
            return
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(url: sourceURL)
        let newPlayer = AVPlayer(playerItem: item)
        let startCM = CMTime(seconds: startTime, preferredTimescale: 600)
        newPlayer.seek(to: startCM, toleranceBefore: .zero, toleranceAfter: .zero)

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

        let playDuration = max(0.3, endTime - startTime)
        stopTimer?.cancel()
        stopTimer = Task {
            try? await Task.sleep(nanoseconds: UInt64(playDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                stopPlayback()
            }
        }
    }

    private func stopPlayback() {
        stopTimer?.cancel()
        stopTimer = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player = nil
        isPlaying = false
    }

    private func performTrim() async {
        stopPlayback()
        errorMessage = nil
        isTrimming = true
        savedToVault = false
        defer { isTrimming = false }

        do {
            let result = try await AudioExportService.trimAudio(
                sourceURL: sourceURL,
                startTime: startTime,
                endTime: endTime,
                suggestedTitle: title.isEmpty ? "TikKit_Ringtone" : title
            )
            trimmedResult = result

            if autoSaveToVault {
                if vaultStore.saveFile(
                    from: result.fileURL,
                    kind: .audio,
                    title: result.displayTitle,
                    subtitle: "\(formatTime(endTime - startTime)) • \(result.formatLabel)",
                    preferredExtension: "m4a"
                ) != nil {
                    savedToVault = true
                }
            }

            onToast("Cắt xong đoạn \(formatTime(endTime - startTime))!")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = clamped.truncatingRemainder(dividingBy: 60)
        if mins > 0 {
            return String(format: "%d:%04.1f", mins, secs)
        }
        return String(format: "%.1fs", secs)
    }
}
