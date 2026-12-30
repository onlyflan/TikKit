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

enum VaultRestoreMode {
    case merge
    case replace
}

struct VaultItem: Codable, Identifiable, Equatable {
    let id: UUID
    let kind: VaultItemKind
    let fileName: String
    var title: String
    let subtitle: String
    let fileSizeBytes: Int
    let createdAt: Date
    var isFavorite: Bool
    var tags: [String]

    init(
        id: UUID,
        kind: VaultItemKind,
        fileName: String,
        title: String,
        subtitle: String,
        fileSizeBytes: Int,
        createdAt: Date,
        isFavorite: Bool = false,
        tags: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.title = title
        self.subtitle = subtitle
        self.fileSizeBytes = fileSizeBytes
        self.createdAt = createdAt
        self.isFavorite = isFavorite
        self.tags = tags
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, fileName, title, subtitle, fileSizeBytes, createdAt, isFavorite, tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(VaultItemKind.self, forKey: .kind)
        fileName = try container.decode(String.self, forKey: .fileName)
        title = try container.decode(String.self, forKey: .title)
        subtitle = try container.decode(String.self, forKey: .subtitle)
        fileSizeBytes = try container.decode(Int.self, forKey: .fileSizeBytes)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    }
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

    var allTags: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for item in items {
            for tag in item.tags {
                let key = tag.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    ordered.append(tag)
                }
            }
        }
        return ordered.sorted()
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
        preferredExtension: String,
        tags: [String] = []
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
                createdAt: Date(),
                isFavorite: false,
                tags: normalizeTags(tags)
            )
            items.insert(item, at: 0)
            persistIndex()
            return item
        } catch {
            return nil
        }
    }

    func toggleFavorite(_ item: VaultItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isFavorite.toggle()
        persistIndex()
    }

    func rename(_ item: VaultItem, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].title = trimmed
        persistIndex()
    }

    func updateTags(for item: VaultItem, tags: [String]) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].tags = normalizeTags(tags)
        persistIndex()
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

    func exportBackupZip() throws -> URL {
        persistIndex()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let stamp = formatter.string(from: Date())
        let zipURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TikKit_Vault_Backup_\(stamp).zip")
        try SimpleZipArchive.createZip(from: vaultDirectory, to: zipURL)
        return zipURL
    }

    @discardableResult
    func restoreBackupZip(from zipURL: URL, mode: VaultRestoreMode) throws -> Int {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("tikkit_restore_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        try SimpleZipArchive.extractZip(at: zipURL, to: stagingDir)

        let stagedIndexURL = stagingDir.appendingPathComponent("index.json")
        guard let indexData = try? Data(contentsOf: stagedIndexURL),
              let importedItems = try? JSONDecoder().decode([VaultItem].self, from: indexData) else {
            throw ZipArchiveError.invalidArchive
        }

        if mode == .replace {
            clearAll()
        }

        let existingIDs = Set(items.map { $0.id })
        var restoredCount = 0

        for item in importedItems {
            let safeName = (item.fileName as NSString).lastPathComponent
            let srcURL = stagingDir.appendingPathComponent(safeName)
            guard fm.fileExists(atPath: srcURL.path) else { continue }
            if mode == .merge && existingIDs.contains(item.id) {
                continue
            }

            let dstFileName: String
            if mode == .merge && fm.fileExists(atPath: vaultDirectory.appendingPathComponent(safeName).path) {
                let ext = (safeName as NSString).pathExtension
                dstFileName = ext.isEmpty ? UUID().uuidString : "\(UUID().uuidString).\(ext)"
            } else {
                dstFileName = safeName
            }

            let dstURL = vaultDirectory.appendingPathComponent(dstFileName)
            if fm.fileExists(atPath: dstURL.path) {
                try? fm.removeItem(at: dstURL)
            }
            try fm.copyItem(at: srcURL, to: dstURL)

            let updatedItem = VaultItem(
                id: item.id,
                kind: item.kind,
                fileName: dstFileName,
                title: item.title,
                subtitle: item.subtitle,
                fileSizeBytes: item.fileSizeBytes,
                createdAt: item.createdAt,
                isFavorite: item.isFavorite,
                tags: normalizeTags(item.tags)
            )
            items.append(updatedItem)
            restoredCount += 1
        }

        items.sort { $0.createdAt > $1.createdAt }
        persistIndex()
        return restoredCount
    }

    private func normalizeTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in raw {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                result.append(trimmed)
            }
        }
        return result
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([VaultItem].self, from: data) else {
            items = []
            return
        }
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
