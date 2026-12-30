import SwiftUI

struct HistoryTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(HistoryStore.self) private var historyStore
    let onOpenSettings: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if historyStore.items.isEmpty {
                    ContentUnavailableView(
                        "Chưa có lịch sử",
                        systemImage: "clock",
                        description: Text("Các link TikTok bạn làm sạch sẽ xuất hiện tại đây để copy hoặc tải lại bất cứ lúc nào.")
                    )
                } else {
                    List {
                        ForEach(historyStore.items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.cleanURL)
                                    .font(.footnote.monospaced())
                                    .lineLimit(2)

                                HStack {
                                    Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Copy") {
                                        appState.copyTextToPasteboard(item.cleanURL, toast: "Đã copy link sạch!")
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button("Tải lại") {
                                        appState.inputText = item.cleanURL
                                        appState.selectedTab = .home
                                        Task { await appState.cleanAndLoadVideo(rawInput: item.cleanURL) }
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            historyStore.delete(at: offsets)
                        }
                    }
                }
            }
            .navigationTitle("Lịch sử link")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !historyStore.items.isEmpty {
                        Button("Xoá hết", role: .destructive) {
                            historyStore.clearAll()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onOpenSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Cài đặt")
                }
            }
        }
    }
}
