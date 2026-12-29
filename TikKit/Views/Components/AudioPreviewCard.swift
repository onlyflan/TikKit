import AVFoundation
import SwiftUI

struct AudioPreviewCard: View {
    let audio: ExportedAudioResult
    let author: String
    let onShare: () -> Void
    var onTrim: (() -> Void)? = nil

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    Text(audio.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(audio.formatLabel)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                            .foregroundStyle(.tint)

                        Text(MediaExportHelper.formatByteCount(audio.fileSizeBytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                        if !author.isEmpty {
                            Text("• \(author)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()
            }

            Button {
                onShare()
            } label: {
                Label("Lưu vào Tệp / Chia sẻ \(audio.formatLabel)", systemImage: "square.and.arrow.up.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)

            if let onTrim {
                Button {
                    stopPlayback()
                    onTrim()
                } label: {
                    Label("Cắt đoạn / Làm nhạc chuông", systemImage: "scissors")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }

            Text("Bấm nút trên → chọn \"Lưu vào Tệp\" để lưu nhạc về iPhone hoặc gửi qua Messenger, Zalo, AirDrop, GarageBand.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onChange(of: audio.fileURL) { _, _ in
            stopPlayback()
        }
        .onDisappear {
            stopPlayback()
        }
    }

    private func togglePlayback() {
        if isPlaying {
            player?.pause()
            isPlaying = false
            return
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)

        if player == nil {
            let item = AVPlayerItem(url: audio.fileURL)
            let newPlayer = AVPlayer(playerItem: item)
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in
                newPlayer.seek(to: .zero)
                isPlaying = false
            }
            player = newPlayer
        }

        player?.play()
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
