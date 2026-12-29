import SwiftUI

struct StickerStudioView: View {
    let videoURL: URL
    let duration: Double
    let onToast: (String) -> Void
    let onError: (String) -> Void

    @State private var selectedTime: Double = 0
    @State private var rawFrameImage: UIImage?
    @State private var isLoadingFrame = false
    @State private var frameExtractTask: Task<Void, Never>?

    @State private var style = StickerStyleConfig()
    @State private var isProcessingSticker = false
    @State private var stickerResult: GeneratedStickerResult?
    @State private var shareItems: [Any] = []
    @State private var showingShareSheet = false

    private var safeDuration: Double {
        max(0.1, duration)
    }

    var body: some View {
        VStack(spacing: 16) {
            // Frame Picker Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Chọn đúng khoảnh khắc", systemImage: "film")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.2fs / %.2fs", selectedTime, safeDuration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.28))

                    if let rawFrameImage {
                        Image(uiImage: rawFrameImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        ProgressView("Đang lấy khung hình...")
                    }

                    if isLoadingFrame {
                        ProgressView()
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .frame(height: 250)

                Slider(value: Binding(
                    get: { selectedTime },
                    set: { newValue in
                        selectedTime = newValue
                        scheduleFrameExtraction(at: newValue)
                    }
                ), in: 0...safeDuration)

                // Precision Frame Stepper
                HStack(spacing: 8) {
                    Button("-0.5s") { stepTime(by: -0.5) }
                    Button("-1 frame") { stepTime(by: -1.0 / 30.0) }
                    Spacer()
                    Button("+1 frame") { stepTime(by: 1.0 / 30.0) }
                    Button("+0.5s") { stepTime(by: 0.5) }
                }
                .font(.caption.bold())
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // AI Sticker Style Options
            VStack(alignment: .leading, spacing: 12) {
                Label("Tuỳ chỉnh Sticker AI", systemImage: "wand.and.stars")
                    .font(.headline)

                Toggle("Tách nền AI tự động (On-Device Vision)", isOn: $style.removeBackground)
                    .font(.subheadline)

                HStack {
                    Text("Độ dày viền: \(Int(style.borderWidth))px")
                        .font(.subheadline)
                        .frame(width: 120, alignment: .leading)
                    Slider(value: $style.borderWidth, in: 0...24, step: 1)
                }

                if style.borderWidth > 0 {
                    HStack(spacing: 10) {
                        Text("Màu viền")
                            .font(.subheadline)
                        Spacer()
                        ForEach(StickerBorderColor.allCases) { colorOption in
                            Button {
                                style.borderColor = colorOption
                            } label: {
                                Circle()
                                    .fill(Color(uiColor: colorOption.uiColor))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                style.borderColor == colorOption ? Color.accentColor : Color.gray.opacity(0.5),
                                                lineWidth: style.borderColor == colorOption ? 3 : 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(colorOption.rawValue)
                        }
                    }
                }

                if style.removeBackground {
                    Toggle("Đổ bóng nhẹ cho nổi bật", isOn: $style.addShadow)
                        .font(.subheadline)
                }

                HStack(spacing: 8) {
                    TextField("Chữ trên Sticker (VD: Ảo thật đấy...)", text: $style.captionText)
                        .textFieldStyle(.roundedBorder)
                    Picker("Vị trí", selection: $style.captionAtTop) {
                        Text("Dưới").tag(false)
                        Text("Trên").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Generate Sticker CTA
            Button {
                Task { await generateSticker() }
            } label: {
                HStack {
                    if isProcessingSticker {
                        ProgressView()
                            .tint(.white)
                        Text("AI đang tách nền trên iPhone...")
                    } else {
                        Image(systemName: "person.and.background.dotted")
                        Text(style.removeBackground ? "Tách nền AI & Tạo Sticker" : "Tạo Sticker từ khung hình")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isProcessingSticker || rawFrameImage == nil)

            // Sticker Result Preview & Messenger Actions
            if let stickerResult {
                VStack(spacing: 12) {
                    HStack {
                        Label("Sticker 512×512 PNG trong suốt", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(MediaExportHelper.formatByteCount(stickerResult.pngData.count))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    ZStack {
                        CheckerboardBackground(squareSize: 12)
                        Image(uiImage: stickerResult.image)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    }
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )

                    Button {
                        MediaExportHelper.copyStickerPNGToPasteboard(stickerResult.pngData)
                        onToast("Đã copy Sticker trong suốt! Dán thẳng vào Messenger / Zalo / iMessage")
                    } label: {
                        Label("Copy Sticker (Dán vào Messenger)", systemImage: "doc.on.clipboard.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 10) {
                        Button {
                            shareItems = [stickerResult.fileURL]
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
                                    try await MediaExportHelper.saveFileToPhotos(stickerResult.fileURL)
                                    onToast("Đã lưu Sticker PNG vào Ảnh! Nhấn giữ trong Ảnh để thêm vào bàn phím iOS")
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

                    Text("Mẹo iMessage/Bàn phím iOS: Lưu vào Ảnh → mở ảnh → nhấn giữ chủ thể → chọn \"Thêm nhãn dán\" để dùng mọi lúc trên bàn phím iPhone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .onAppear {
            selectedTime = min(safeDuration * 0.2, 1.0)
            scheduleFrameExtraction(at: selectedTime)
        }
        .onChange(of: videoURL) { _, _ in
            stickerResult = nil
            selectedTime = min(safeDuration * 0.2, 1.0)
            scheduleFrameExtraction(at: selectedTime)
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareSheetPresenter(items: shareItems)
        }
    }

    private func stepTime(by delta: Double) {
        let next = max(0, min(safeDuration, selectedTime + delta))
        selectedTime = next
        scheduleFrameExtraction(at: next)
    }

    private func scheduleFrameExtraction(at seconds: Double) {
        frameExtractTask?.cancel()
        frameExtractTask = Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            isLoadingFrame = true
            defer { isLoadingFrame = false }

            do {
                let frame = try await AIStickerProcessor.extractFrame(from: videoURL, at: seconds)
                guard !Task.isCancelled else { return }
                rawFrameImage = frame
            } catch {
                if !Task.isCancelled {
                    onError(error.localizedDescription)
                }
            }
        }
    }

    private func generateSticker() async {
        guard let rawFrameImage else { return }
        isProcessingSticker = true
        defer { isProcessingSticker = false }

        do {
            let result = try await AIStickerProcessor.generateSticker(from: rawFrameImage, style: style)
            stickerResult = result
            onToast("Tạo xong Sticker PNG trong suốt!")
        } catch {
            onError(error.localizedDescription)
        }
    }
}
