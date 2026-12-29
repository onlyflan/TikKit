import AVFoundation
import AVKit
import SwiftUI

struct GIFStudioView: View {
    let videoURL: URL
    let duration: Double
    let onToast: (String) -> Void
    let onError: (String) -> Void

    @State private var player: AVPlayer?
    @State private var config = GIFExportConfig()
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportedGIF: GIFExportResult?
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
                                let maxEnd = min(safeDuration, config.startTime + 12.0)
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
                    ForEach([2.0, 3.0, 5.0, 8.0], id: \.self) { len in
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

                HStack {
                    Text("FPS")
                        .font(.subheadline)
                    Spacer()
                    Picker("FPS", selection: $config.fps) {
                        Text("10").tag(10)
                        Text("12").tag(12)
                        Text("15").tag(15)
                        Text("20").tag(20)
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
                        Text("Nét 640p").tag(CGFloat(640))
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
            Button {
                Task { await generateGIF() }
            } label: {
                HStack {
                    if isExporting {
                        ProgressView()
                            .tint(.white)
                        Text("Đang tạo GIF... \(Int(exportProgress * 100))%")
                    } else {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                        Text("Tạo GIF ngay")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isExporting)

            if isExporting {
                ProgressView(value: exportProgress)
                    .tint(.accentColor)
            }

            // Exported GIF Preview & Messenger Actions
            if let exportedGIF {
                VStack(spacing: 12) {
                    HStack {
                        Label("GIF đã sẵn sàng", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Spacer()
                        Text("\(MediaExportHelper.formatByteCount(exportedGIF.fileSizeBytes)) • \(exportedGIF.frameCount) frames")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    AnimatedGIFView(gifData: exportedGIF.data)
                        .frame(height: 220)
                        .frame(maxWidth: .infinity)
                        .background(Color.black.opacity(0.25))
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
            setupPlayer()
        }
        .onDisappear {
            player?.pause()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareSheetPresenter(items: shareItems)
        }
    }

    private func setupPlayer() {
        player?.pause()
        let newPlayer = AVPlayer(url: videoURL)
        player = newPlayer
        config.startTime = 0
        config.endTime = min(safeDuration, 3.0)
        seekPlayer(to: 0)
    }

    private func seekPlayer(to seconds: Double) {
        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        player?.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func previewSelectedRange() {
        seekPlayer(to: config.startTime)
        player?.play()
    }

    private func generateGIF() async {
        player?.pause()
        isExporting = true
        exportProgress = 0
        defer { isExporting = false }

        do {
            let result = try await GIFExporter.export(videoURL: videoURL, config: config) { progress in
                Task { @MainActor in
                    exportProgress = progress
                }
            }
            exportedGIF = result
            onToast("Tạo xong GIF (\(MediaExportHelper.formatByteCount(result.fileSizeBytes)))!")
        } catch {
            onError(error.localizedDescription)
        }
    }
}
