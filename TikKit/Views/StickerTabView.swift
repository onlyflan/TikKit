import SwiftUI

struct StickerTabView: View {
    @Environment(AppState.self) private var appState
    let onPickVideo: () -> Void
    let onPickImage: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if appState.stickerSourceImage != nil || appState.videoURL != nil {
                    ScrollView {
                        VStack(spacing: 14) {
                            if let directImage = appState.stickerSourceImage {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(appState.stickerSourceLabel.isEmpty ? "Ảnh đang chọn" : appState.stickerSourceLabel)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text("Chế độ tách nền trực tiếp từ ảnh")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if appState.videoURL != nil {
                                        Button("Dùng video") {
                                            appState.clearDirectStickerImage()
                                        }
                                        .font(.caption.bold())
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    Button {
                                        onPickImage()
                                    } label: {
                                        Label("Đổi ảnh", systemImage: "photo")
                                            .font(.caption.bold())
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                                StickerStudioView(
                                    videoURL: appState.videoURL,
                                    duration: appState.videoDuration,
                                    directImage: directImage,
                                    onToast: { appState.showToast($0) },
                                    onError: { appState.errorMessage = $0 }
                                )
                            } else if let videoURL = appState.videoURL {
                                ActiveVideoHeaderBar(
                                    title: appState.videoTitle,
                                    author: appState.videoAuthor,
                                    duration: appState.videoDuration,
                                    onChangeVideo: onPickVideo,
                                    onPickImage: onPickImage
                                )

                                StickerStudioView(
                                    videoURL: videoURL,
                                    duration: appState.videoDuration,
                                    directImage: nil,
                                    onToast: { appState.showToast($0) },
                                    onError: { appState.errorMessage = $0 }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                } else {
                    EmptyStudioPlaceholder(
                        icon: "person.and.background.dotted",
                        title: "Chưa có video hoặc ảnh",
                        subtitle: "Nạp video TikTok, chọn video hoặc chọn thẳng 1 ảnh từ Thư viện ảnh để tách nền AI tạo Sticker.",
                        onPasteLink: {
                            appState.selectedTab = .home
                            appState.pasteFromClipboardAndProcess()
                        },
                        onPickPhoto: onPickVideo,
                        onPickImage: onPickImage
                    )
                }
            }
            .navigationTitle("Sticker AI")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
