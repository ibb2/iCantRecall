//
//  Timeline.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 20/12/2026.
//

import Foundation
import ImageIO
import SwiftUI

struct Timeline: View {
    let captureCount: Int

    @State private var screenshots: [AppDatabase.Screenshot] = []
    @State private var errorMessage: String?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(screenshots) { screenshot in
                    ScreenshotThumbnail(screenshot: screenshot)
                }
            }
            .padding(16)
        }
        .frame(height: 182)
        .overlay {
            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: captureCount) {
            do {
                let latest = try await Self.loadScreenshots()
                guard !Task.isCancelled else { return }
                screenshots = latest
                errorMessage = nil
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    @concurrent
    private static func loadScreenshots() async throws -> [AppDatabase.Screenshot] {
        try AppDatabase.shared.get().allScreenshots()
    }
}

private struct ScreenshotThumbnail: View {
    let screenshot: AppDatabase.Screenshot
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 150)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Screenshot from \(screenshot.capturedAt.formatted())")
        .help(screenshot.capturedAt.formatted())
        .task(id: screenshot.url) {
            thumbnail = await Self.loadThumbnail(from: screenshot.url)
        }
    }

    @concurrent
    private static func loadThumbnail(from url: URL) async -> CGImage? {
        guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

#Preview {
    Timeline(captureCount: 0)
}
