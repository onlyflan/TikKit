import Foundation
import Observation

@MainActor
@Observable
final class HistoryStore {
    private(set) var items: [CleanLinkResult] = []

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxItems: Int

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "tikkit.cleanLinkHistory.v1",
        maxItems: Int = 100
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.maxItems = maxItems
        load()
    }

    func append(_ item: CleanLinkResult) {
        items.removeAll { $0.cleanURL == item.cleanURL }
        items.insert(item, at: 0)
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        persist()
    }

    func delete(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        persist()
    }

    func delete(_ item: CleanLinkResult) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    func clearAll() {
        items.removeAll()
        defaults.removeObject(forKey: storageKey)
    }

    func filtered(by query: String) -> [CleanLinkResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.cleanURL.lowercased().contains(trimmed)
                || $0.originalURL.lowercased().contains(trimmed)
                || $0.platform.displayName.lowercased().contains(trimmed)
                || ($0.videoID?.lowercased().contains(trimmed) ?? false)
        }
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(items) {
            defaults.set(encoded, forKey: storageKey)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([CleanLinkResult].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }
}
