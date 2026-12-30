import ObjectiveC
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let rootView = ShareExtensionRootView(
            extensionContext: extensionContext,
            onOpenURL: { [weak self] url in
                self?.openHostApp(url: url)
            },
            onDismiss: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)

        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        hosting.didMove(toParent: self)
    }

    /// Invokes UIApplication.open(_:options:completionHandler:) safely from a Share Extension on iOS 17 & iOS 18+.
    private func openHostApp(url: URL) {
        let openSelector = NSSelectorFromString("openURL:options:completionHandler:")
        typealias OpenURLIMP = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, Any?) -> Void

        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: openSelector),
               let method = class_getMethodImplementation(type(of: current), openSelector) {
                let fn = unsafeBitCast(method, to: OpenURLIMP.self)
                fn(current, openSelector, url as NSURL, [:], nil)
                return
            }
            responder = current.next
        }
    }
}

private enum SharePayload {
    case loading
    case cleanedLink(CleanLinkResult)
    case sharedMovie
    case sharedImage(UIImage)
    case error(String)
}

private struct ShareExtensionRootView: View {
    let extensionContext: NSExtensionContext?
    let onOpenURL: (URL) -> Void
    let onDismiss: () -> Void

    @State private var payload: SharePayload = .loading
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                switch payload {
                case .loading:
                    Spacer()
                    ProgressView("Đang làm sạch link TikTok...")
                        .font(.headline)
                    Spacer()

                case .cleanedLink(let result):
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Link sạch sẵn sàng", systemImage: "checkmark.shield.fill")
                                .font(.headline)
                                .foregroundStyle(.green)
                            Spacer()
                            if result.removedParamsCount > 0 {
                                Text("Đã xoá \(result.removedParamsCount) mã tracking")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.green.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                        }

                        Text(result.cleanURL)
                            .font(.footnote.monospaced())
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button {
                            UIPasteboard.general.string = result.cleanURL
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                                onDismiss()
                            }
                        } label: {
                            Label(
                                copied ? "Đã Copy Link Sạch!" : "Copy Link Sạch & Quay lại",
                                systemImage: copied ? "checkmark" : "doc.on.doc.fill"
                            )
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            UIPasteboard.general.string = result.cleanURL
                            if let deepLink = TikTokLinkCleaner.makeImportDeepLink(for: result.cleanURL) {
                                onOpenURL(deepLink)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onDismiss()
                            }
                        } label: {
                            Label("Mở TikKit để tạo GIF / Sticker AI", systemImage: "sparkles")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Spacer()

                case .sharedMovie:
                    VStack(spacing: 14) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 42))
                            .foregroundStyle(.tint)
                        Text("Video từ Thư viện ảnh")
                            .font(.headline)
                        Text("Mở TikKit để chọn video này và tạo GIF hoặc tách nền Sticker AI với đầy đủ RAM của máy.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Button {
                            if let url = URL(string: "tikkit://pick-photo") {
                                onOpenURL(url)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onDismiss()
                            }
                        } label: {
                            Label("Mở TikKit chọn video", systemImage: "arrow.up.forward.app.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Spacer()

                case .sharedImage(let image):
                    VStack(spacing: 14) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        Text("Sẵn sàng tách nền Sticker AI")
                            .font(.headline)
                        Text("TikKit sẽ mở ảnh này trong tab Sticker AI để tách nền & thêm viền trực tiếp trên iPhone.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Button {
                            if let pngData = image.pngData() {
                                UIPasteboard.general.setData(pngData, forPasteboardType: UTType.png.identifier)
                            } else {
                                UIPasteboard.general.image = image
                            }
                            if let url = URL(string: "tikkit://import-image") {
                                onOpenURL(url)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onDismiss()
                            }
                        } label: {
                            Label("Tách nền Sticker AI trong TikKit", systemImage: "wand.and.stars")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Spacer()

                case .error(let msg):
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text(msg)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .padding(20)
            .navigationTitle("TikKit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        onDismiss()
                    }
                }
            }
        }
        .task {
            await processExtensionInput()
        }
    }

    private func processExtensionInput() async {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            payload = .error("Không nhận được dữ liệu chia sẻ.")
            return
        }

        let providers = items.flatMap { $0.attachments ?? [] }

        // 1. Check URL attachment
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let urlString = await loadURLString(from: provider, typeIdentifier: UTType.url.identifier) {
                await cleanAndDisplay(urlString)
                return
            }
        }

        // 2. Check plain text attachment (TikTok iOS often shares link inside text)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = await loadURLString(from: provider, typeIdentifier: UTType.plainText.identifier) {
                await cleanAndDisplay(text)
                return
            }
        }

        // 3. Check movie attachment (shared from Photos)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            payload = .sharedMovie
            return
        }

        // 4. Check image attachment (shared from Photos / Safari)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            if let image = await loadImage(from: provider, typeIdentifier: UTType.image.identifier) {
                payload = .sharedImage(downscaleIfNeeded(image, maxDimension: 1600))
                return
            }
        }

        payload = .error("Không tìm thấy link, video hoặc ảnh trong nội dung chia sẻ.")
    }

    private func cleanAndDisplay(_ rawText: String) async {
        do {
            let cleaned = try await TikTokLinkCleaner.clean(rawText)
            payload = .cleanedLink(cleaned)
        } catch {
            payload = .error(error.localizedDescription)
        }
    }

    private func loadImage(from provider: NSItemProvider, typeIdentifier: String) async -> UIImage? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let image = item as? UIImage {
                    continuation.resume(returning: image)
                } else if let url = item as? URL, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                    continuation.resume(returning: image)
                } else if let data = item as? Data, let image = UIImage(data: data) {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func downscaleIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return image }
        let scale = maxDimension / maxSide
        let targetSize = CGSize(
            width: (image.size.width * scale).rounded(),
            height: (image.size.height * scale).rounded()
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private func loadURLString(from provider: NSItemProvider, typeIdentifier: String) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url.absoluteString)
                } else if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: str)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
