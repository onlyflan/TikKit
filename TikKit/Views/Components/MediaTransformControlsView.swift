import AVFoundation
import SwiftUI
import UIKit

/// Reusable Rotate Left / Rotate Right / Flip Horizontal / Flip Vertical / Reset control bar.
struct MediaTransformControlsView: View {
    @Binding var transform: MediaTransform
    var title: String = "Xoay & Lật"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline)
                if let summary = transform.summaryLabel {
                    Text(summary)
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(.tint)
                }
                Spacer()
                if !transform.isIdentity {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            transform.reset()
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Label("Đặt lại", systemImage: "arrow.counterclockwise")
                            .font(.caption2.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            HStack(spacing: 8) {
                transformButton(
                    icon: "rotate.left",
                    label: "-90°",
                    isActive: false
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        transform.rotateLeft()
                    }
                }

                transformButton(
                    icon: "rotate.right",
                    label: "+90°",
                    isActive: transform.rotation != .deg0
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        transform.rotateRight()
                    }
                }

                transformButton(
                    icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    label: "Lật ngang",
                    isActive: transform.flipHorizontal
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        transform.toggleFlipHorizontal()
                    }
                }

                transformButton(
                    icon: "arrow.up.and.down.righttriangle.up.righttriangle.down",
                    label: "Lật dọc",
                    isActive: transform.flipVertical
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        transform.toggleFlipVertical()
                    }
                }
            }
        }
    }

    private func transformButton(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                Text(label)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                isActive ? Color.accentColor : Color.secondary.opacity(0.14),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .foregroundStyle(isActive ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

/// Horizontal filter preset picker shared across GIF Studio, Sticker AI, and Video Editor.
struct MediaFilterStripView: View {
    @Binding var selectedFilter: MediaColorFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bộ lọc màu")
                    .font(.subheadline)
                Spacer()
                if selectedFilter != .none {
                    Text(selectedFilter.rawValue)
                        .font(.caption2.bold())
                        .foregroundStyle(.tint)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MediaColorFilter.allCases) { filter in
                        let isSelected = selectedFilter == filter
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedFilter = filter
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Label(filter.rawValue, systemImage: filter.iconName)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.accentColor : Color.secondary.opacity(0.14),
                                    in: Capsule()
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Horizontal crop preset strip supporting all aspect ratios (Gốc, 1:1, 4:3, 3:4, 16:9, 9:16).
struct MediaCropPresetStripView: View {
    @Binding var selectedPreset: MediaCropPreset

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Tỉ lệ cắt")
                    .font(.subheadline)
                Spacer()
                if selectedPreset != .original {
                    Text(selectedPreset.rawValue)
                        .font(.caption2.bold())
                        .foregroundStyle(.tint)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MediaCropPreset.allCases) { preset in
                        let isSelected = selectedPreset == preset
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedPreset = preset
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Text(preset.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.accentColor : Color.secondary.opacity(0.14),
                                    in: Capsule()
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// SwiftUI view modifier providing instant GPU preview approximations for MediaColorFilter on live video layers.
struct MediaColorFilterPreviewModifier: ViewModifier {
    let filter: MediaColorFilter

    func body(content: Content) -> some View {
        switch filter {
        case .none:
            content
        case .vivid:
            content
                .saturation(1.38)
                .contrast(1.12)
                .brightness(0.02)
        case .noir:
            content
                .saturation(0.0)
                .contrast(1.25)
        case .warm:
            content
                .saturation(1.15)
                .colorMultiply(Color(red: 1.0, green: 0.94, blue: 0.84))
        case .vintage:
            content
                .saturation(0.75)
                .contrast(0.95)
                .colorMultiply(Color(red: 1.0, green: 0.94, blue: 0.83))
        case .deepFried:
            content
                .saturation(2.4)
                .contrast(1.65)
                .brightness(0.04)
        }
    }
}

/// Pure AVPlayerLayer wrapper (without rotated/flipped native chrome) so Rotate/Flip/Filter preview stays clean.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }
    }
}

/// Video preview container that rotates/flips/filters only the video surface while keeping playback controls upright.
struct TransformableVideoPreviewView: View {
    let player: AVPlayer
    let transform: MediaTransform
    var colorFilter: MediaColorFilter = .none
    var isMuted: Bool = false
    var isPlaying: Bool
    var onTogglePlay: () -> Void

    var body: some View {
        GeometryReader { geo in
            let containerW = max(1, geo.size.width)
            let containerH = max(1, geo.size.height)
            let innerW = transform.rotation.swapsDimensions ? containerH : containerW
            let innerH = transform.rotation.swapsDimensions ? containerW : containerH

            ZStack {
                Color.black

                PlayerLayerView(player: player)
                    .frame(width: innerW, height: innerH)
                    .rotationEffect(.degrees(Double(transform.rotation.degrees)))
                    .scaleEffect(
                        x: transform.flipHorizontal ? -1 : 1,
                        y: transform.flipVertical ? -1 : 1
                    )
                    .modifier(MediaColorFilterPreviewModifier(filter: colorFilter))
                    .animation(.easeInOut(duration: 0.2), value: transform)
                    .animation(.easeInOut(duration: 0.15), value: colorFilter)

                // Upright playback button & status badges
                VStack {
                    HStack(spacing: 6) {
                        if let badge = transform.summaryLabel {
                            Text(badge)
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.65), in: Capsule())
                        }
                        if colorFilter != .none {
                            Label(colorFilter.rawValue, systemImage: colorFilter.iconName)
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.65), in: Capsule())
                        }
                        if isMuted {
                            Image(systemName: "speaker.slash.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(Color.black.opacity(0.65), in: Circle())
                        }
                        Spacer()
                    }
                    .padding(10)

                    Spacer()

                    HStack {
                        Spacer()
                        Button(action: onTogglePlay) {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(Color.black.opacity(0.68), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát video")
                    }
                    .padding(10)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onTogglePlay()
            }
        }
    }
}
