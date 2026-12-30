import XCTest
@testable import TikKit

final class TikKitCoreTests: XCTestCase {
    func testExtractURLFromSharedText() {
        let raw = "Xem video hài cực đỉnh https://vt.tiktok.com/ZSNabcdef/ nhớ thả tim nhé!"
        let url = TikTokLinkCleaner.extractURL(from: raw)
        XCTAssertEqual(url?.absoluteString, "https://vt.tiktok.com/ZSNabcdef/")
    }

    func testExtractVideoAndPhotoIDs() throws {
        let videoURL = try XCTUnwrap(URL(string: "https://www.tiktok.com/@onlyflan/video/7345678901234567890"))
        XCTAssertEqual(TikTokLinkCleaner.extractVideoID(from: videoURL), "7345678901234567890")

        let photoURL = try XCTUnwrap(URL(string: "https://www.tiktok.com/@onlyflan/photo/7345678901234567891"))
        XCTAssertEqual(TikTokLinkCleaner.extractVideoID(from: photoURL), "7345678901234567891")

        let mobileURL = try XCTUnwrap(URL(string: "https://m.tiktok.com/v/7345678901234567892.html"))
        XCTAssertEqual(TikTokLinkCleaner.extractVideoID(from: mobileURL), "7345678901234567892")
    }

    func testMakeImportDeepLink() {
        let target = "https://www.tiktok.com/@user/video/12345"
        let deepLink = TikTokLinkCleaner.makeImportDeepLink(for: target)
        XCTAssertEqual(deepLink?.scheme, "tikkit")
        XCTAssertEqual(deepLink?.host, "import")
        let components = deepLink.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        XCTAssertEqual(components?.queryItems?.first(where: { $0.name == "url" })?.value, target)
    }

    @MainActor
    func testHistoryStoreAddDedupeDeleteAndClear() {
        let suiteName = "com.personal.tikkit.tests.history.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HistoryStore(defaults: defaults, storageKey: "testHistory", maxItems: 5)
        let first = CleanLinkResult(
            originalURL: "https://vt.tiktok.com/1/",
            cleanURL: "https://www.tiktok.com/@a/video/1",
            videoID: "1",
            removedParamsCount: 3
        )
        let second = CleanLinkResult(
            originalURL: "https://vt.tiktok.com/2/",
            cleanURL: "https://www.tiktok.com/@b/video/2",
            videoID: "2",
            removedParamsCount: 2
        )
        let duplicateFirst = CleanLinkResult(
            originalURL: "https://vt.tiktok.com/1-again/",
            cleanURL: "https://www.tiktok.com/@a/video/1",
            videoID: "1",
            removedParamsCount: 4
        )

        store.append(first)
        store.append(second)
        store.append(duplicateFirst)

        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.cleanURL, "https://www.tiktok.com/@a/video/1")
        XCTAssertEqual(store.items.first?.removedParamsCount, 4)

        let reloaded = HistoryStore(defaults: defaults, storageKey: "testHistory", maxItems: 5)
        XCTAssertEqual(reloaded.items.count, 2)

        store.delete(at: IndexSet(integer: 0))
        XCTAssertEqual(store.items.count, 1)

        store.clearAll()
        XCTAssertTrue(store.items.isEmpty)
    }

    @MainActor
    func testVaultStoreSaveReloadAndDelete() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_vault_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceFile = tempDir.appendingPathComponent("sample.png")
        let payload = Data("fake-png-content".utf8)
        try payload.write(to: sourceFile)

        let vaultDir = tempDir.appendingPathComponent("vault", isDirectory: true)
        let store = VaultStore(baseDirectory: vaultDir)
        let saved = try XCTUnwrap(
            store.saveFile(
                from: sourceFile,
                kind: .sticker,
                title: "Test Sticker",
                subtitle: "512x512",
                preferredExtension: "png"
            )
        )

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.totalSizeBytes, payload.count)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: saved).path))

        let reloaded = VaultStore(baseDirectory: vaultDir)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items.first?.title, "Test Sticker")

        reloaded.delete(saved)
        XCTAssertTrue(reloaded.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: saved).path))
    }
}
