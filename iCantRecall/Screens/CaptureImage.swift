import ImageIO
import SwiftUI

struct CaptureImage: View {
    let url: URL
    let pixels: Int?
    var actualSize = false
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?
    @State private var unavailable = false

    private struct Request: Equatable {
        let url: URL
        let pixels: Int?
    }

    var body: some View {
        Group {
            if let image {
                let content = Image(decorative: image, scale: displayScale)
                if actualSize {
                    content
                } else {
                    content.resizable()
                }
            } else {
                Rectangle().fill(.quaternary).aspectRatio(1.6, contentMode: .fit)
                    .overlay {
                        if unavailable { Image(systemName: "photo.badge.exclamationmark") }
                    }
            }
        }
        .task(id: Request(url: url, pixels: pixels)) {
            let result = await Self.decode(url, pixels: pixels)
            guard !Task.isCancelled else { return }
            image = result
            unavailable = result == nil
        }
    }

    @concurrent
    private static func decode(_ url: URL, pixels: Int?) async -> CGImage? {
        guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        guard let pixels else {
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
