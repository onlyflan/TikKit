import SwiftUI
import UIKit

struct TranscriptSheet: View {
    let mediaURL: URL
    let title: String
    let preferOnDevice: Bool
    let onToast: (String) -> Void
    var onCopyText: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var language: SpeechLanguage = .vietnamese
    @State private var isTranscribing = false
    @State private var transcriptText = ""
    @State private var errorMessage: String?
    @State private var transcribeTask: Task<Void, Never>?

    @State private var showingShareSheet = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title.isEmpty ? "Tách lời thoại từ video / âm thanh" : title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)

                    HStack {
                        Text("Ngôn ngữ")
                            .font(.subheadline)
                        Spacer()
                        Picker("Ngôn ngữ", selection: $language) {
                            ForEach(SpeechLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                        .disabled(isTranscribing)
                    }

                    Button {
                        if isTranscribing {
                            transcribeTask?.cancel()
                            isTranscribing = false
                        } else {
                            startTranscription()
                        }
                    } label: {
                        HStack {
                            if isTranscribing {
                                ProgressView()
                                    .tint(.white)
                                Text("Đang nghe & tách chữ... (Chạm để dừng)")
                            } else {
                                Image(systemName: "waveform.and.mic")
                                Text("Bắt đầu tách lời thoại")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if let errorMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Result text box
                ScrollView {
                    if transcriptText.isEmpty && !isTranscribing {
                        VStack(spacing: 10) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 38))
                                .foregroundStyle(.secondary)
                            Text("Bấm \"Bắt đầu tách lời thoại\" để chuyển tiếng nói trong video thành văn bản.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text(preferOnDevice ? "Ưu tiên xử lý trực tiếp trên máy (On-Device) nếu iOS đã hỗ trợ ngôn ngữ." : "Đang bật chế độ nhận diện chuẩn Apple Speech.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(transcriptText.isEmpty ? "Đang lắng nghe âm thanh..." : transcriptText)
                            .font(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !transcriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            if let onCopyText {
                                onCopyText(transcriptText)
                            } else {
                                UIPasteboard.general.string = transcriptText
                                onToast("Đã copy lời thoại!")
                            }
                        } label: {
                            Label("Copy văn bản", systemImage: "doc.on.doc.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            showingShareSheet = true
                        } label: {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 14)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(16)
            .navigationTitle("Tách lời thoại AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        transcribeTask?.cancel()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                transcribeTask?.cancel()
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheetPresenter(items: [transcriptText])
            }
        }
    }

    private func startTranscription() {
        errorMessage = nil
        transcriptText = ""
        isTranscribing = true

        transcribeTask = Task {
            do {
                let finalText = try await SpeechTranscriberService.transcribe(
                    audioOrVideoURL: mediaURL,
                    language: language,
                    preferOnDevice: preferOnDevice
                ) { partial in
                    Task { @MainActor in
                        transcriptText = partial
                    }
                }

                await MainActor.run {
                    transcriptText = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
                    isTranscribing = false
                    if transcriptText.isEmpty {
                        errorMessage = "Không nhận diện được lời thoại rõ ràng trong video này."
                    } else {
                        onToast("Đã tách xong lời thoại!")
                    }
                }
            } catch {
                await MainActor.run {
                    isTranscribing = false
                    if !Task.isCancelled {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}
