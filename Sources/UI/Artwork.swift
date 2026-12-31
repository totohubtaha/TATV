import ImageIO
import SwiftUI

/// Downloads, shrinks and caches artwork so that long lists stay smooth.
final class ImageLoader: @unchecked Sendable {
    static let shared = ImageLoader()
    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        memory.totalCostLimit = 120 * 1024 * 1024
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 300 << 20, directory: URL.cachesDirectory.appending(path: "artwork"))
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: c)
    }
    private func key(_ url: URL, _ size: Int) -> NSString { "\(size)|\(url.absoluteString)" as NSString }
    func cached(_ url: URL, maxPixel: Int) -> UIImage? { memory.object(forKey: key(url, maxPixel)) }

    func image(_ url: URL, maxPixel: Int) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        guard let (data, _) = try? await session.data(from: url), !Task.isCancelled else { return nil }
        let result = await Task.detached(priority: .utility) { () -> UIImage? in
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
        if let result { memory.setObject(result, forKey: key(url, maxPixel), cost: Int(result.size.width * result.size.height * 4)) }
        return result
    }
}

struct RemoteImage: View {
    let link: String?
    var maxPixel = 420
    var fit = false
    var placeholder = "film"
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill).transition(.opacity)
            } else {
                LinearGradient(colors: [TA.indigo.opacity(0.35), TA.raised], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: placeholder).font(.ta(.title2)).foregroundStyle(.white.opacity(0.25))
            }
        }
        .task(id: link) {
            guard let link, let url = URL(string: link) else { image = nil; return }
            if let hit = ImageLoader.shared.cached(url, maxPixel: maxPixel) { image = hit; return }
            image = nil
            let loaded = await ImageLoader.shared.image(url, maxPixel: maxPixel)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
        }
        .accessibilityHidden(true)
    }
}

struct PosterCard: View {
    let title: String
    let link: String?
    var rating = 0.0
    var progress: Double?
    var showsTitle = true

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay { RemoteImage(link: link) }
                .overlay(alignment: .bottom) { if let progress { ProgressStrip(value: progress).padding(8) } }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(TA.line))
                .overlay(alignment: .topTrailing) {
                    if rating > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").foregroundStyle(TA.star)
                            Text(rating, format: .number.precision(.fractionLength(1)))
                        }
                        .font(.ta(.caption2, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(7)
                    }
                }
            if showsTitle { Text(title).font(.ta(.footnote, .medium)).foregroundStyle(TA.text).lineLimit(1) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct ProgressStrip: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(TA.accent).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct ChannelLogo: View {
    let link: String?
    var size: CGFloat = 56
    var body: some View {
        RemoteImage(link: link, maxPixel: 200, fit: true, placeholder: "tv")
            .padding(6)
            .frame(width: size, height: size)
            .background(TA.raised)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).strokeBorder(TA.line))
    }
}
