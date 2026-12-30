import SwiftUI

struct HistoryTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(HistoryStore.self) private var historyStore
    let onOpenSettings: () -> Void

    @State private var searchText = ""

    private var filteredItems: [CleanLinkResult] {
        historyStore.filtered(by: searchText)
    }

    var body: some View {
        NavigationStack {
            Group {
                if historyStore.items.isEmpty {
                    ContentUnavailableView(
                        "Chưa có lịch sử",
                        systemImage: "clock",
                        description: Text("Các link bạn làm sạch sẽ xuất hiện tại đây để copy hoặc tải lại bất cứ lúc nào.")
                    )
                } else if filteredItems.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        ForEach(filteredItems) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Label(item.platform.displayName, systemImage: item.platform.iconName)
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.tint)

                                    if item.removedParamsCount > 0 {
                                        Text("-\(item.removedParamsCount) tham số")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }

                                    Spacer()

                                    Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Text(item.cleanURL)
                                    .font(.footnote.monospaced())
                                    .lineLimit(2)

                                HStack {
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
                                        appState.startCleanAndLoadVideo(rawInput: item.cleanURL)
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            let targets = offsets.map { filteredItems[$0] }
                            for target in targets {
                                historyStore.delete(target)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Lịch sử link")
            .searchable(text: $searchText, prompt: "Tìm link hoặc nền tảng...")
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
