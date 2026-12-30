import Foundation
import Observation

enum VaultItemKind: String, Codable, CaseIterable, Identifiable {
    case gif
    case sticker
    case audio
    case frame

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gif: return "GIF"
        case .sticker: return "Sticker"
        case .audio: return "Âm thanh"
        case .frame: return "Ảnh HD"
        }
    }

    var iconName: String {
        switch self {
        case .gif: return "sparkles.rectangle.stack.fill"
        case .sticker: return "person.and.background.dotted"
        case .audio: return "music.note"
        case .frame: return "photo.fill"
        }
    }
}

struct VaultItem: Codable, Identifiable, Equatable {
    let id: UUID
    let kind: VaultItemKind
    let fileName: String
    let title: String
    let subtitle: String
    let fileSizeBytes: Int
    let createdAt: Date
}

@MainActor
@Observable
final class VaultStore {
    private(set) var items: [VaultItem] = []

    let vaultDirectory: URL

    static var defaultVaultDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("TikKitVault", isDirectory: true)
    }

    static var vaultDirectory: URL {
        let dir = defaultVaultDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var indexURL: URL {
        vaultDirectory.appendingPathComponent("index.json")
    }

    var totalSizeBytes: Int {
        items.reduce(0) { $0 + $1.fileSizeBytes }
    }

    init(baseDirectory: URL? = nil) {
        let dir = baseDirectory ?? Self.defaultVaultDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        self.vaultDirectory = dir
        loadIndex()
    }

    func fileURL(for item: VaultItem) -> URL {
        vaultDirectory.appendingPathComponent(item.fileName)
    }

    @discardableResult
    func saveFile(
        from sourceURL: URL,
        kind: VaultItemKind,
        title: String,
        subtitle: String,
        preferredExtension: String
    ) -> VaultItem? {
        let cleanExt = preferredExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let ext = cleanExt.isEmpty ? sourceURL.pathExtension.lowercased() : cleanExt
        let fileName = "\(UUID().uuidString).\(ext.isEmpty ? "bin" : ext)"
        let destination = vaultDirectory.appendingPathComponent(fileName)

        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            let attrs = try FileManager.default.attributesOfItem(atPath: destination.path)
            let size = (attrs[.size] as? Int) ?? 0

            let item = VaultItem(
                id: UUID(),
                kind: kind,
                fileName: fileName,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : title,
                subtitle: subtitle,
                fileSizeBytes: size,
                createdAt: Date()
            )
            items.insert(item, at: 0)
            persistIndex()
            return item
        } catch {
            return nil
        }
    }

    func delete(_ item: VaultItem) {
        let url = fileURL(for: item)
        ThumbnailCache.shared.invalidate(url: url)
        try? FileManager.default.removeItem(at: url)
        items.removeAll { $0.id == item.id }
        persistIndex()
    }

    func clearAll() {
        for item in items {
            let url = fileURL(for: item)
            ThumbnailCache.shared.invalidate(url: url)
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll()
        persistIndex()
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([VaultItem].self, from: data) else {
            items = []
            return
        }
        // Only keep items whose backing file still exists on disk.
        let valid = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        items = valid
        if valid.count != decoded.count {
            persistIndex()
        }
    }

    private func persistIndex() {
        guard let encoded = try? JSONEncoder().encode(items) else { return }
        try? encoded.write(to: indexURL, options: .atomic)
    }
}
