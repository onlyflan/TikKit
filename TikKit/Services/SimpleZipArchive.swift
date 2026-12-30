import Compression
import Foundation

enum ZipArchiveError: LocalizedError {
    case invalidArchive
    case unsupportedCompressionMethod(UInt16)
    case corruptedData
    case pathTraversalDetected(String)
    case ioFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "File sao lưu .zip không hợp lệ hoặc bị hỏng."
        case .unsupportedCompressionMethod(let method):
            return "Phương thức nén ZIP không được hỗ trợ (\(method))."
        case .corruptedData:
            return "Dữ liệu trong file .zip không khớp mã kiểm tra CRC32."
        case .pathTraversalDetected(let name):
            return "Phát hiện đường dẫn không an toàn trong file .zip: \(name)"
        case .ioFailed(let msg):
            return "Lỗi đọc/ghi file .zip: \(msg)"
        }
    }
}

/// Pure-Swift ZIP archive creator (STORE) and extractor (STORE + raw DEFLATE via Apple Compression framework) with Zip-Slip protection.
enum SimpleZipArchive {
    private static let crcTable: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    static func crc32(of data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    static func createZip(from directoryURL: URL, to destinationZipURL: URL) throws {
        let fm = FileManager.default
        let resolvedDir = directoryURL.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = fm.enumerator(
            at: resolvedDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw ZipArchiveError.ioFailed("Không thể đọc thư mục cần sao lưu.")
        }

        let basePath = resolvedDir.path
        var files: [(relativePath: String, url: URL)] = []

        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let fullPath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard fullPath.hasPrefix(basePath + "/") else { continue }
            let relPath = String(fullPath.dropFirst(basePath.count + 1))
            files.append((relativePath: relPath, url: fileURL))
        }

        files.sort { $0.relativePath < $1.relativePath }

        var archive = Data()
        var centralDirectory = Data()
        var entryCount: UInt16 = 0

        for entry in files {
            let fileData = try Data(contentsOf: entry.url)
            let nameData = Data(entry.relativePath.utf8)
            let checksum = crc32(of: fileData)
            let localOffset = UInt32(archive.count)
            let size = UInt32(fileData.count)
            let nameLen = UInt16(nameData.count)
            let flags: UInt16 = 0x0800 // UTF-8 filename encoding

            // Local file header (30 bytes + name)
            archive.appendUInt32LE(0x04034B50)
            archive.appendUInt16LE(20) // version needed
            archive.appendUInt16LE(flags)
            archive.appendUInt16LE(0) // method 0 = STORE
            archive.appendUInt16LE(0) // mod time
            archive.appendUInt16LE(0) // mod date
            archive.appendUInt32LE(checksum)
            archive.appendUInt32LE(size)
            archive.appendUInt32LE(size)
            archive.appendUInt16LE(nameLen)
            archive.appendUInt16LE(0) // extra length
            archive.append(nameData)
            archive.append(fileData)

            // Central directory header (46 bytes + name)
            centralDirectory.appendUInt32LE(0x02014B50)
            centralDirectory.appendUInt16LE(20) // version made by
            centralDirectory.appendUInt16LE(20) // version needed
            centralDirectory.appendUInt16LE(flags)
            centralDirectory.appendUInt16LE(0) // method 0 = STORE
            centralDirectory.appendUInt16LE(0) // mod time
            centralDirectory.appendUInt16LE(0) // mod date
            centralDirectory.appendUInt32LE(checksum)
            centralDirectory.appendUInt32LE(size)
            centralDirectory.appendUInt32LE(size)
            centralDirectory.appendUInt16LE(nameLen)
            centralDirectory.appendUInt16LE(0) // extra length
            centralDirectory.appendUInt16LE(0) // comment length
            centralDirectory.appendUInt16LE(0) // disk number
            centralDirectory.appendUInt16LE(0) // internal attrs
            centralDirectory.appendUInt32LE(0) // external attrs
            centralDirectory.appendUInt32LE(localOffset)
            centralDirectory.append(nameData)

            entryCount &+= 1
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of Central Directory (22 bytes)
        archive.appendUInt32LE(0x06054B50)
        archive.appendUInt16LE(0) // disk number
        archive.appendUInt16LE(0) // cd start disk
        archive.appendUInt16LE(entryCount)
        archive.appendUInt16LE(entryCount)
        archive.appendUInt32LE(cdSize)
        archive.appendUInt32LE(cdOffset)
        archive.appendUInt16LE(0) // comment length

        if fm.fileExists(atPath: destinationZipURL.path) {
            try fm.removeItem(at: destinationZipURL)
        }
        try archive.write(to: destinationZipURL, options: .atomic)
    }

    static func extractZip(at zipURL: URL, to destinationDirectory: URL) throws {
        let data = try Data(contentsOf: zipURL)
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw ZipArchiveError.invalidArchive
        }

        // Locate EOCD record searching backwards (max comment length = 65535)
        let searchStart = max(0, bytes.count - (22 + 65535))
        var eocdOffset: Int?
        var idx = bytes.count - 22
        while idx >= searchStart {
            if readUInt32LE(bytes, at: idx) == 0x06054B50 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else {
            throw ZipArchiveError.invalidArchive
        }

        let entryCount = Int(readUInt16LE(bytes, at: eocd + 10))
        let cdOffset = Int(readUInt32LE(bytes, at: eocd + 16))
        guard cdOffset >= 0, cdOffset <= bytes.count else {
            throw ZipArchiveError.invalidArchive
        }

        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationDirectory.path) {
            try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        }
        let resolvedRootURL = destinationDirectory.resolvingSymlinksInPath().standardizedFileURL
        let canonicalRoot = resolvedRootURL.path

        var cursor = cdOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count,
                  readUInt32LE(bytes, at: cursor) == 0x02014B50 else {
                throw ZipArchiveError.invalidArchive
            }

            let method = readUInt16LE(bytes, at: cursor + 10)
            let expectedCRC = readUInt32LE(bytes, at: cursor + 16)
            let compressedSize = Int(readUInt32LE(bytes, at: cursor + 20))
            let uncompressedSize = Int(readUInt32LE(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16LE(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16LE(bytes, at: cursor + 30))
            let commentLen = Int(readUInt16LE(bytes, at: cursor + 32))
            let externalAttrs = readUInt32LE(bytes, at: cursor + 38)
            let localHeaderOffset = Int(readUInt32LE(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLen + extraLen + commentLen <= bytes.count else {
                throw ZipArchiveError.invalidArchive
            }

            let entryName = String(decoding: bytes[nameStart..<(nameStart + nameLen)], as: UTF8.self)
            cursor = nameStart + nameLen + extraLen + commentLen

            // Reject unsafe absolute paths, traversal segments, and symbolic links.
            if entryName.hasPrefix("/") || entryName.hasPrefix("\\") || entryName.contains("\0") {
                throw ZipArchiveError.pathTraversalDetected(entryName)
            }
            let components = entryName.split(separator: "/").map(String.init)
            if components.contains("..") {
                throw ZipArchiveError.pathTraversalDetected(entryName)
            }
            let unixFileType = (externalAttrs >> 16) & 0xF000
            if unixFileType == 0xA000 { // S_IFLNK
                throw ZipArchiveError.pathTraversalDetected(entryName)
            }

            let targetURL = resolvedRootURL.appendingPathComponent(entryName)
            let canonicalTarget = targetURL.standardizedFileURL.path
            guard canonicalTarget == canonicalRoot || canonicalTarget.hasPrefix(canonicalRoot + "/") else {
                throw ZipArchiveError.pathTraversalDetected(entryName)
            }

            if entryName.hasSuffix("/") {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }

            // Read compressed payload via Local File Header
            guard localHeaderOffset + 30 <= bytes.count,
                  readUInt32LE(bytes, at: localHeaderOffset) == 0x04034B50 else {
                throw ZipArchiveError.invalidArchive
            }
            let localNameLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataStart >= 0, dataEnd <= bytes.count else {
                throw ZipArchiveError.invalidArchive
            }

            let compressedSlice = Data(bytes[dataStart..<dataEnd])
            let fileData: Data
            switch method {
            case 0:
                fileData = compressedSlice
            case 8:
                fileData = try inflateRawDeflate(compressedSlice, expectedSize: uncompressedSize)
            default:
                throw ZipArchiveError.unsupportedCompressionMethod(method)
            }

            if crc32(of: fileData) != expectedCRC {
                throw ZipArchiveError.corruptedData
            }

            let parentDir = targetURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parentDir.path) {
                try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }
            try fileData.write(to: targetURL, options: .atomic)
        }
    }

    static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 && compressed.isEmpty {
            return Data()
        }
        var capacity = max(expectedSize, compressed.count * 4, 1024)
        for _ in 0..<6 {
            var destination = Data(count: capacity)
            let decodedCount = destination.withUnsafeMutableBytes { dstPtr -> Int in
                guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compressed.withUnsafeBytes { srcPtr -> Int in
                    guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && (expectedSize == 0 || decodedCount == expectedSize || decodedCount < capacity) {
                destination.count = decodedCount
                return destination
            }
            capacity *= 2
        }
        throw ZipArchiveError.corruptedData
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
