import Bindings
import CryptoKit
import Foundation
import ImageIO
import SwiftUI

private extension URL {
    var usesLocalXIcon: Bool {
        guard let site = host?.lowercased() else { return false }
        return ["x.com", "twitter.com"].contains { site == $0 || site.hasSuffix("." + $0) }
    }
}

extension Notification.Name {
    static let websiteIconSaved = Notification.Name("Hotkey.websiteIconSaved")
}

private final class IconRequest: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor WebsiteIcons {
    static let shared = WebsiteIcons()
    private var loading = Set<URL>()
    private let thumbnails = NSCache<NSURL, CGImage>()
    private let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("com.shashank.hotkey/WebsiteIcons", isDirectory: true)

    private init() { thumbnails.countLimit = 96 }

    private func file(_ origin: URL) -> URL? {
        let digest = SHA256.hash(data: Data(origin.absoluteString.utf8))
        return directory?.appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined() + ".png")
    }

    // Rendering and startup only use the local cache.
    func cached(_ url: URL) -> CGImage? {
        guard let origin = Library.faviconURL(for: url) else { return nil }
        if let hit = thumbnails.object(forKey: origin as NSURL) { return hit }
        guard let path = file(origin), let data = try? Data(contentsOf: path),
              let image = decode(data) else { return nil }
        thumbnails.setObject(image, forKey: origin as NSURL)
        return image
    }

    private func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              (1...2048).contains(width), (1...2048).contains(height) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 52,
                                       kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // Called only after a new website action has been persisted.
    func fetchIfMissing(_ url: URL) async -> Bool {
        guard !url.usesLocalXIcon, let origin = Library.faviconURL(for: url),
              let directory, let path = file(origin),
              cached(url) == nil, loading.insert(origin).inserted else { return false }
        defer { loading.remove(origin) }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration: config, delegate: IconRequest(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(from: origin)
            let limit = 512 * 1024
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.expectedContentLength <= Int64(limit) else { return false }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { return false }
                data.append(byte)
            }
            guard let image = decode(data) else { return false }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let png = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(writer, image, nil)
            guard CGImageDestinationFinalize(writer) else { return false }
            try (png as Data).write(to: path, options: .atomic)
            thumbnails.setObject(image, forKey: origin as NSURL)
            return true
        } catch { return false }
    }
}

struct WebsiteIcon: View {
    let url: URL
    @State private var image: CGImage?
    @State private var revision = 0

    var body: some View {
        Group {
            if url.usesLocalXIcon {
                GeometryReader { bounds in
                    let side = min(bounds.size.width, bounds.size.height)
                    ZStack {
                        RoundedRectangle(cornerRadius: side * 0.22).fill(Color.black)
                        Text("𝕏").font(.system(size: side * 0.80)).foregroundStyle(Color.white)
                    }
                    .overlay(RoundedRectangle(cornerRadius: side * 0.22).strokeBorder(Color.white.opacity(0.24)))
                    .frame(width: side, height: side)
                }
            } else if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(Color.accentColor)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .websiteIconSaved)) { note in
            if let saved = note.object as? URL, Library.faviconURL(for: saved) == Library.faviconURL(for: url) {
                revision += 1
            }
        }
        .task(id: revision) {
            guard !url.usesLocalXIcon else { return }
            let result = await WebsiteIcons.shared.cached(url)
            if !Task.isCancelled { image = result }
        }
        .accessibilityHidden(true)
    }
}
