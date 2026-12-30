import SwiftUI

struct ActiveVideoHeaderBar: View {
    let title: String
    let author: String
    let duration: Double
    let onChangeVideo: () -> Void
    var onPickImage: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Video đang chỉnh sửa" : title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(author) • \(String(format: "%.1fs", duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let onPickImage {
                Button {
                    onPickImage()
                } label: {
                    Image(systemName: "photo")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Chọn ảnh làm Sticker")
            }
            Button {
                onChangeVideo()
            } label: {
                Label("Đổi video", systemImage: "film")
                    .font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct EmptyStudioPlaceholder: View {
    let icon: String
    let title: String
    let subtitle: String
    let onPasteLink: () -> Void
    let onPickPhoto: () -> Void
    var onPickImage: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 52))
                .foregroundStyle(.tint)

            VStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            VStack(spacing: 10) {
                Button {
                    onPasteLink()
                } label: {
                    Label("Dán link TikTok từ Clipboard", systemImage: "doc.on.clipboard.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onPickPhoto()
                } label: {
                    Label("Chọn video từ Thư viện ảnh", systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)

                if let onPickImage {
                    Button {
                        onPickImage()
                    } label: {
                        Label("Chọn ảnh làm Sticker AI", systemImage: "photo.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: 260)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .padding(16)
    }
}
