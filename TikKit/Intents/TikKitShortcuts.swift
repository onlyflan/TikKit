import AppIntents
import Foundation
import UIKit

extension Notification.Name {
    static let tikkitShortcutCommand = Notification.Name("com.personal.tikkit.shortcutCommand")
}

enum ShortcutCommand: Equatable {
    case importURL(String)
    case pasteAndProcess
}

final class ShortcutCommandBridge: @unchecked Sendable {
    static let shared = ShortcutCommandBridge()
    private let lock = NSLock()
    private var pending: ShortcutCommand?

    private init() {}

    func enqueue(_ command: ShortcutCommand) {
        lock.lock()
        pending = command
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .tikkitShortcutCommand, object: nil)
        }
    }

    func consume() -> ShortcutCommand? {
        lock.lock()
        defer { lock.unlock() }
        let current = pending
        pending = nil
        return current
    }
}

struct CleanTikTokLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Làm sạch link TikTok"
    static let description = IntentDescription("Xoá mã tracking khỏi link truyền vào hoặc link đang copy trong Clipboard, rồi copy lại link sạch.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Link cần làm sạch (để trống để lấy Clipboard)")
    var inputURL: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let raw: String?
        if let inputURL, !inputURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            raw = inputURL
        } else {
            raw = await MainActor.run { UIPasteboard.general.string }
        }

        guard let source = raw, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TikTokLinkError.noURLFound
        }

        let cleaned = try await TikTokLinkCleaner.clean(source)
        await MainActor.run {
            UIPasteboard.general.string = cleaned.cleanURL
        }

        return .result(
            value: cleaned.cleanURL,
            dialog: "Đã xoá \(cleaned.removedParamsCount) mã tracking và copy link sạch!"
        )
    }
}

struct OpenTikKitImportIntent: AppIntent {
    static let title: LocalizedStringResource = "Mở & Tải link bằng TikKit"
    static let description = IntentDescription("Mở TikKit để tự làm sạch link và tải video, slide ảnh hoặc âm thanh.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Link video hoặc slide")
    var inputURL: String?

    func perform() async throws -> some IntentResult {
        if let inputURL, !inputURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ShortcutCommandBridge.shared.enqueue(.importURL(inputURL))
        } else {
            ShortcutCommandBridge.shared.enqueue(.pasteAndProcess)
        }
        return .result()
    }
}

struct QuickPasteImportIntent: AppIntent {
    static let title: LocalizedStringResource = "Dán nhanh & Xử lý Clipboard"
    static let description = IntentDescription("Mở TikKit, tự dán link đang có trong Clipboard và bắt đầu xử lý ngay.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        ShortcutCommandBridge.shared.enqueue(.pasteAndProcess)
        return .result()
    }
}

struct TikKitShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CleanTikTokLinkIntent(),
            phrases: [
                "Làm sạch link với \(.applicationName)",
                "Lọc tracking bằng \(.applicationName)"
            ],
            shortTitle: "Làm sạch link",
            systemImageName: "checkmark.shield.fill"
        )
        AppShortcut(
            intent: QuickPasteImportIntent(),
            phrases: [
                "Tải video vừa copy bằng \(.applicationName)",
                "Dán nhanh vào \(.applicationName)"
            ],
            shortTitle: "Dán nhanh Clipboard",
            systemImageName: "doc.on.clipboard.fill"
        )
        AppShortcut(
            intent: OpenTikKitImportIntent(),
            phrases: [
                "Mở link trong \(.applicationName)"
            ],
            shortTitle: "Mở & Tải link",
            systemImageName: "arrow.down.circle.fill"
        )
    }
}
