import AVFoundation
import SwiftUI

struct AudioTrimmerSheet: View {
    let sourceURL: URL
    let title: String
    let author: String
    let autoSaveToVault: Bool
    let onToast: (String) -> Void

    @Environment(VaultStore.self) private var vaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var duration: Double = 0
    @State private var startTime: Double = 0
    @State private var endTime: Double = 30
    @State private var fadeInSeconds: Double = 0
    @State private var fadeOutSeconds: Double = 0
    @State private var waveformBars: [Float] = []
    @State private var isLoadingDuration = true

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var playheadTime: Double = 0
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?
    @State private var stopTimer: Task<Void, Never>?

    @State private var isTrimming = false
    @State private var trimmedResult: ExportedAudioResult?
    @State private var savedToVault = false
    @State private var errorMessage: String?

    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private let fadeOptions: [Double] = [0, 0.5, 1.0, 2.0]

    private var safeDuration: Double {
        max(1.0, duration)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if isLoadingDuration {
                        ProgressView("Đang đọc âm thanh & dựng sóng âm...")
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
                async let dur = AudioExportService.loadDuration(of: sourceURL)
                async let bars = AudioWaveformGenerator.generate(from: sourceURL, barCount: 64)
                let (loadedDur, loadedBars) = await (dur, bars)
                duration = loadedDur
                waveformBars = loadedBars
                startTime = 0
                endTime = min(loadedDur, 30.0)
                playheadTime = 0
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

            WaveformRangeTrimmerView(
                bars: waveformBars.isEmpty ? Array(repeating: 0.25, count: 64) : waveformBars,
                duration: safeDuration,
                startTime: $startTime,
                endTime: $endTime,
                playheadTime: isPlaying ? playheadTime : nil,
                onChanged: {
                    stopPlayback()
                }
            )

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

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Fade-in (nhỏ dần đầu)")
                        .font(.caption)
                    Spacer()
                    Picker("Fade-in", selection: $fadeInSeconds) {
                        ForEach(fadeOptions, id: \.self) { val in
                            Text(val == 0 ? "Tắt" : "\(formatFade(val))").tag(val)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 210)
                }

                HStack {
                    Text("Fade-out (nhỏ dần cuối)")
                        .font(.caption)
                    Spacer()
                    Picker("Fade-out", selection: $fadeOutSeconds) {
                        ForEach(fadeOptions, id: \.self) { val in
                            Text(val == 0 ? "Tắt" : "\(formatFade(val))").tag(val)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 210)
                }
            }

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
        playheadTime = startTime

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            stopPlayback()
        }

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { currentTime in
            let secs = CMTimeGetSeconds(currentTime)
            if secs.isFinite {
                playheadTime = secs
            }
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
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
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
                suggestedTitle: title.isEmpty ? "TikKit_Ringtone" : title,
                fadeInSeconds: fadeInSeconds,
                fadeOutSeconds: fadeOutSeconds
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

    private func formatFade(_ seconds: Double) -> String {
        seconds == floor(seconds) ? "\(Int(seconds))s" : String(format: "%.1fs", seconds)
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

private struct WaveformRangeTrimmerView: View {
    let bars: [Float]
    let duration: Double
    @Binding var startTime: Double
    @Binding var endTime: Double
    let playheadTime: Double?
    let onChanged: () -> Void

    @State private var dragStartAnchor: Double?
    @State private var dragEndAnchor: Double?

    private let height: CGFloat = 76
    private let handleWidth: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let usableWidth = max(1, geo.size.width - handleWidth * 2)
            let startRatio = min(1.0, max(0.0, startTime / max(0.5, duration)))
            let endRatio = min(1.0, max(0.0, endTime / max(0.5, duration)))
            let startX = handleWidth + CGFloat(startRatio) * usableWidth
            let endX = handleWidth + CGFloat(endRatio) * usableWidth

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.06))

                // Waveform bars
                HStack(spacing: 2) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, amp in
                        let barRatio = bars.count > 1 ? Double(idx) / Double(bars.count - 1) : 0
                        let isActive = barRatio >= startRatio && barRatio <= endRatio
                        Capsule()
                            .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.35))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(6, CGFloat(amp) * (height - 20)))
                    }
                }
                .padding(.horizontal, handleWidth + 2)

                // Active window highlight
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .frame(width: max(handleWidth * 2, endX - startX + handleWidth * 2), height: height)
                    .offset(x: startX - handleWidth)
                    .allowsHitTesting(false)

                if let playheadTime {
                    let playRatio = min(1.0, max(0.0, playheadTime / max(0.5, duration)))
                    let playX = handleWidth + CGFloat(playRatio) * usableWidth
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 2, height: height - 8)
                        .offset(x: playX - 1)
                        .allowsHitTesting(false)
                }

                // Start handle
                waveHandle(isLeft: true)
                    .offset(x: startX - handleWidth)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragStartAnchor == nil { dragStartAnchor = startTime }
                                let delta = Double(value.translation.width / usableWidth) * duration
                                let next = max(0, min(endTime - 0.5, (dragStartAnchor ?? startTime) + delta))
                                startTime = next
                                onChanged()
                            }
                            .onEnded { _ in dragStartAnchor = nil }
                    )

                // End handle
                waveHandle(isLeft: false)
                    .offset(x: endX)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragEndAnchor == nil { dragEndAnchor = endTime }
                                let delta = Double(value.translation.width / usableWidth) * duration
                                let next = min(duration, max(startTime + 0.5, (dragEndAnchor ?? endTime) + delta))
                                endTime = next
                                onChanged()
                            }
                            .onEnded { _ in dragEndAnchor = nil }
                    )
            }
        }
        .frame(height: height)
    }

    private func waveHandle(isLeft: Bool) -> some View {
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: isLeft ? 8 : 0,
                bottomLeadingRadius: isLeft ? 8 : 0,
                bottomTrailingRadius: isLeft ? 0 : 8,
                topTrailingRadius: isLeft ? 0 : 8
            )
            .fill(Color.accentColor)
            .frame(width: handleWidth, height: height)

            Capsule()
                .fill(Color.white.opacity(0.95))
                .frame(width: 3, height: 26)
        }
        .contentShape(Rectangle().inset(by: -8))
    }
}
