import SwiftUI

struct GIFTabView: View {
    @Environment(AppState.self) private var appState
    let onPickPhoto: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let videoURL = appState.videoURL {
                    ScrollView {
                        VStack(spacing: 14) {
                            ActiveVideoHeaderBar(
                                title: appState.videoTitle,
                                author: appState.videoAuthor,
                                duration: appState.videoDuration,
                                onChangeVideo: onPickPhoto
                            )

                            GIFStudioView(
                                videoURL: videoURL,
                                duration: appState.videoDuration,
                                onToast: { appState.showToast($0) },
                                onError: { appState.errorMessage = $0 }
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                } else {
                    EmptyStudioPlaceholder(
                        icon: "sparkles.rectangle.stack",
                        title: "Chưa có video để tạo GIF",
                        subtitle: "Tải video từ link TikTok hoặc chọn 1 video trong Thư viện ảnh để cắt GIF hoặc Sticker động không nền.",
                        onPasteLink: {
                            appState.selectedTab = .home
                            appState.pasteFromClipboardAndProcess()
                        },
                        onPickPhoto: onPickPhoto
                    )
                }
            }
            .navigationTitle("Tạo GIF")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
