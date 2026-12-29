import SwiftUI

struct SlideGalleryCard: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vaultStore: VaultStore

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "photo.stack.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)

                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.videoTitle.isEmpty ? "Bài Slide ảnh TikTok" : appState.videoTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("\(appState.videoAuthor) • \(appState.slideImageURLs.count) ảnh gốc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !appState.musicTitle.isEmpty {
                        Label(appState.musicTitle, systemImage: "music.note")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(appState.slideImageURLs.enumerated()), id: \.offset) { index, url in
                    ZStack(alignment: .topLeading) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            case .failure:
                                ZStack {
                                    Color.secondary.opacity(0.15)
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                            default:
                                ZStack {
                                    Color.secondary.opacity(0.12)
                                    ProgressView()
                                }
                            }
                        }
                        .frame(height: 118)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Text("#\(index + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(5)
                    }
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 4) {
                            Button {
                                Task { await appState.saveSingleSlideToPhotos(url: url, index: index) }
                            } label: {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Color.black.opacity(0.65), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Lưu ảnh #\(index + 1)")

                            Spacer()

                            Button {
                                Task { await appState.sendSlideToStickerStudio(url: url, index: index) }
                            } label: {
                                Image(systemName: "wand.and.stars")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Color.accentColor.opacity(0.9), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tạo Sticker từ ảnh #\(index + 1)")
                        }
                        .padding(5)
                    }
                    .contextMenu {
                        Button {
                            Task { await appState.saveSingleSlideToPhotos(url: url, index: index) }
                        } label: {
                            Label("Lưu ảnh #\(index + 1) về Ảnh", systemImage: "photo.badge.arrow.down")
                        }

                        Button {
                            Task { await appState.sendSlideToStickerStudio(url: url, index: index) }
                        } label: {
                            Label("Tách nền tạo Sticker AI", systemImage: "wand.and.stars")
                        }
                    }
                }
            }

            if appState.isSavingSlides {
                ProgressView(value: appState.slideSaveProgress)
                    .tint(.accentColor)
            }

            Button {
                Task { await appState.saveAllSlidesToPhotos() }
            } label: {
                HStack(spacing: 6) {
                    if appState.isSavingSlides {
                        ProgressView()
                            .tint(.white)
                        Text("Đang lưu ảnh... \(Int(appState.slideSaveProgress * 100))%")
                    } else {
                        Image(systemName: "square.and.arrow.down.on.square.fill")
                        Text("Lưu tất cả \(appState.slideImageURLs.count) ảnh về Ảnh")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isSavingSlides)

            if appState.musicDownloadURL != nil {
                Button {
                    Task { await appState.prepareAudioDownload(vaultStore: vaultStore) }
                } label: {
                    HStack(spacing: 6) {
                        if appState.isExportingAudio {
                            ProgressView()
                        } else {
                            Image(systemName: "music.note")
                        }
                        Text("Tải MP3 nhạc nền")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .disabled(appState.isExportingAudio)
            }

            Text("Mẹo: Chạm nút đũa phép góc phải mỗi ảnh để đưa thẳng vào Sticker AI tách nền.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
