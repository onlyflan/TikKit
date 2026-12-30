import Compression
import XCTest
@testable import TikKit

final class VaultBackupAndZipTests: XCTestCase {
    func testLegacyVaultItemDecoding() throws {
        let legacyJSON = """
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "kind": "sticker",
          "fileName": "abc.png",
          "title": "Meme cũ",
          "subtitle": "512x512",
          "fileSizeBytes": 1234,
          "createdAt": 0
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(VaultItem.self, from: legacyJSON)
        XCTAssertEqual(decoded.title, "Meme cũ")
        XCTAssertFalse(decoded.isFavorite)
        XCTAssertTrue(decoded.tags.isEmpty)
    }

    @MainActor
    func testFavoriteRenameAndTags() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_vault_meta_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sampleFile = tempDir.appendingPathComponent("a.png")
        try Data("png-bytes".utf8).write(to: sampleFile)

        let vaultDir = tempDir.appendingPathComponent("vault", isDirectory: true)
        let store = VaultStore(baseDirectory: vaultDir)
        let item = try XCTUnwrap(store.saveFile(from: sampleFile, kind: .sticker, title: "Old", subtitle: "sub", preferredExtension: "png"))

        store.toggleFavorite(item)
        store.rename(item, to: "New Title")
        store.updateTags(for: item, tags: ["Hài", "mèo", "Mèo"])

        let reloaded = VaultStore(baseDirectory: vaultDir)
        let updated = try XCTUnwrap(reloaded.items.first)
        XCTAssertTrue(updated.isFavorite)
        XCTAssertEqual(updated.title, "New Title")
        XCTAssertEqual(updated.tags.count, 2)
        XCTAssertEqual(reloaded.allTags.count, 2)
    }

    func testSimpleZipRoundtripAndCRC() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_zip_test_\(UUID().uuidString)", isDirectory: true)
        let srcDir = root.appendingPathComponent("src", isDirectory: true)
        let dstDir = root.appendingPathComponent("dst", isDirectory: true)
        let zipURL = root.appendingPathComponent("backup.zip")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fileAData = Data("hello world".utf8)
        let fileBData = Data(repeating: 0xAB, count: 4096)
        try fileAData.write(to: srcDir.appendingPathComponent("hello.txt"))
        try fileBData.write(to: srcDir.appendingPathComponent("blob.bin"))

        try SimpleZipArchive.createZip(from: srcDir, to: zipURL)
        try SimpleZipArchive.extractZip(at: zipURL, to: dstDir)

        XCTAssertEqual(try Data(contentsOf: dstDir.appendingPathComponent("hello.txt")), fileAData)
        XCTAssertEqual(try Data(contentsOf: dstDir.appendingPathComponent("blob.bin")), fileBData)
    }

    func testRawDeflateDecompression() throws {
        let original = Data(repeating: 0x41, count: 2048) + Data("TikKit ZIP DEFLATE Test 12345!".utf8)
        let capacity = original.count + 256
        var encoded = Data(count: capacity)
        let encodedCount = encoded.withUnsafeMutableBytes { dstPtr -> Int in
            guard let dst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return original.withUnsafeBytes { srcPtr -> Int in
                guard let src = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_encode_buffer(dst, capacity, src, original.count, nil, COMPRESSION_ZLIB)
            }
        }
        XCTAssertGreaterThan(encodedCount, 0)
        encoded.count = encodedCount

        let decoded = try SimpleZipArchive.inflateRawDeflate(encoded, expectedSize: original.count)
        XCTAssertEqual(decoded, original)
    }

    func testZipSlipPathTraversalRejected() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_zipslip_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let badName = Data("../evil.txt".utf8)
        let payload = Data("owned".utf8)
        let crc = SimpleZipArchive.crc32(of: payload)

        func le16(_ v: UInt16) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 2) }
        func le32(_ v: UInt32) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 4) }

        var archive = Data()
        archive.append(le32(0x04034B50))
        archive.append(le16(20)); archive.append(le16(0x0800)); archive.append(le16(0))
        archive.append(le16(0)); archive.append(le16(0))
        archive.append(le32(crc)); archive.append(le32(UInt32(payload.count))); archive.append(le32(UInt32(payload.count)))
        archive.append(le16(UInt16(badName.count))); archive.append(le16(0))
        archive.append(badName); archive.append(payload)

        let cdOffset = UInt32(archive.count)
        var cd = Data()
        cd.append(le32(0x02014B50))
        cd.append(le16(20)); cd.append(le16(20)); cd.append(le16(0x0800)); cd.append(le16(0))
        cd.append(le16(0)); cd.append(le16(0))
        cd.append(le32(crc)); cd.append(le32(UInt32(payload.count))); cd.append(le32(UInt32(payload.count)))
        cd.append(le16(UInt16(badName.count))); cd.append(le16(0)); cd.append(le16(0))
        cd.append(le16(0)); cd.append(le16(0)); cd.append(le32(0)); cd.append(le32(0))
        cd.append(badName)

        archive.append(cd)
        archive.append(le32(0x06054B50))
        archive.append(le16(0)); archive.append(le16(0)); archive.append(le16(1)); archive.append(le16(1))
        archive.append(le32(UInt32(cd.count))); archive.append(le32(cdOffset)); archive.append(le16(0))

        let badZipURL = root.appendingPathComponent("evil.zip")
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try archive.write(to: badZipURL)

        XCTAssertThrowsError(try SimpleZipArchive.extractZip(at: badZipURL, to: outDir)) { error in
            guard case ZipArchiveError.pathTraversalDetected = error else {
                return XCTFail("Expected pathTraversalDetected, got \(error)")
            }
        }
    }

    @MainActor
    func testVaultBackupAndRestoreMergeAndReplace() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tikkit_vault_backup_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let file1 = root.appendingPathComponent("one.png")
        let file2 = root.appendingPathComponent("two.gif")
        try Data("sticker-1".utf8).write(to: file1)
        try Data("gif-2".utf8).write(to: file2)

        let vaultDir = root.appendingPathComponent("vault", isDirectory: true)
        let store = VaultStore(baseDirectory: vaultDir)
        let saved1 = try XCTUnwrap(store.saveFile(from: file1, kind: .sticker, title: "One", subtitle: "s1", preferredExtension: "png", tags: ["Meme"]))
        store.toggleFavorite(saved1)

        let backupZip = try store.exportBackupZip()
        defer { try? FileManager.default.removeItem(at: backupZip) }

        // Test replace mode after clear
        store.clearAll()
        XCTAssertTrue(store.items.isEmpty)
        let replacedCount = try store.restoreBackupZip(from: backupZip, mode: .replace)
        XCTAssertEqual(replacedCount, 1)
        XCTAssertEqual(store.items.first?.title, "One")
        XCTAssertEqual(store.items.first?.isFavorite, true)
        XCTAssertEqual(store.items.first?.tags, ["Meme"])

        // Test merge mode with an extra item (should skip duplicate ID)
        _ = store.saveFile(from: file2, kind: .gif, title: "Two", subtitle: "g2", preferredExtension: "gif")
        let mergedCount = try store.restoreBackupZip(from: backupZip, mode: .merge)
        XCTAssertEqual(mergedCount, 0)
        XCTAssertEqual(store.items.count, 2)
    }
}
