import Foundation
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MediaExportError: LocalizedError {
    case photoLibraryDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .photoLibraryDenied:
            return "Chưa cấp quyền lưu vào Thư viện ảnh. Hãy bật trong Cài đặt → TikKit → Ảnh."
        case .saveFailed(let msg):
            return "Lưu vào Thư viện ảnh thất bại: \(msg)"
        }
    }
}

enum MediaExportHelper {
    /// Copies animated GIF data directly to clipboard so pasting into Messenger / Zalo / Telegram / iMessage sends an animated GIF.
    static func copyGIFToPasteboard(_ gifData: Data) {
        UIPasteboard.general.setData(gifData, forPasteboardType: UTType.gif.identifier)
    }

    /// Copies transparent PNG sticker data to clipboard preserving alpha channel for Messenger / Zalo / Telegram / iMessage.
    static func copyStickerPNGToPasteboard(_ pngData: Data) {
        UIPasteboard.general.setData(pngData, forPasteboardType: UTType.png.identifier)
    }

    /// Saves a GIF, transparent PNG, or MP4 file to Photos while preserving animation and transparency.
    static func saveFileToPhotos(_ fileURL: URL, isVideo: Bool = false) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw MediaExportError.photoLibraryDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let resourceType: PHAssetResourceType = isVideo ? .video : .photo
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = false
                request.addResource(with: resourceType, fileURL: fileURL, options: options)
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: MediaExportError.saveFailed(error.localizedDescription))
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: MediaExportError.saveFailed("Không rõ nguyên nhân."))
                }
            }
        }
    }

    static func formatByteCount(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

struct ShareSheetPresenter: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
