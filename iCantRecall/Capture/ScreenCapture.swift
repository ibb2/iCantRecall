//
//  ScreenCapture.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import Observation
import UniformTypeIdentifiers
import ImageIO
import ScreenCaptureKit

@MainActor
@Observable
final class ScreenCapture {
    var isPaused = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    var timeStamp: [TimeInterval] = []

    @ObservationIgnored private var database: AppDatabase?

    init(automaticallyCapture: Bool = true) {
        guard automaticallyCapture else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
                guard let self else { return }
                if !self.isPaused {
                    await self.snap()
                }
            }
        }
    }

    deinit {
        timer?.cancel()
    }

    private func openDatabase() throws -> AppDatabase {
        if let database { return database }
        let database = try AppDatabase()
        self.database = database
        return database
    }

    func snap() async {
        do {
            let database = try openDatabase()
            let configuration = SCScreenshotConfiguration()
            configuration.fileURL = nil

            let availableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = availableContent.displays.first else {
                print("no display available")
                return
            }

            let filter = SCContentFilter(display: display, including: availableContent.applications.filter({$0.bundleIdentifier != Bundle.main.bundleIdentifier }), exceptingWindows: [])

            let screenshotManager = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            if let screenshot = screenshotManager.sdrImage {
                try store(screenshot, in: database, capturedAt: .now)
            } else {
                print("Capture returned no SDR image")
            }
        } catch {
            print("Screenshot failed: \(error)")
        }
    }

    func store(_ image: CGImage, in database: AppDatabase, capturedAt: Date) throws {
        let hash = dHash(image: image)
        if let hash, let previous = try database.latestScreenshot(),
           FileManager.default.fileExists(atPath: previous.url.path(percentEncoded: false)),
           let previousHash = previous.hash ?? loadCGImage(from: previous.url).flatMap(dHash) {
            let duplicate = (hash ^ previousHash).nonzeroBitCount <= 2
            if previous.hash == nil || duplicate {
                try database.updateScreenshot(url: previous.url, hash: previousHash,
                                              seenAt: duplicate ? capturedAt : nil)
            }
            if duplicate {
                print("Skipped duplicate screenshot")
                return
            }
        }

        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            png, UTType.png.identifier as CFString, 1, nil
        ) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        try database.saveScreenshot(png: png as Data, hash: hash, capturedAt: capturedAt)
        timeStamp.append(capturedAt.timeIntervalSince1970)
    }
}

private func dHash(image: CGImage) -> Int64? {
    // dHash algorithm
    // https://www.hackerfactor.com/blog/index.php?/archives/529-Kind-of-Like-That.html
            
    guard let context = CGContext(
        data: nil, // Core Graphics automatically allocates and manages the memory
        width: 9,
        height: 8,
        bitsPerComponent: 8,
        bytesPerRow: 9, // 0 lets Core Graphics calculate the optimal row stride
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    ) else { return nil }
    
    context.draw(image, in: CGRect(x: 0, y:0, width: 9, height: 8))
    
    guard let pixelData = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var dHash: Int64 = 0
    
    // This for loop should get each pixel for each row and compare brightness
    for y in 0..<8 {
        for x in 0..<8 {
            let index = y * context.bytesPerRow + x
            
            let pixel = pixelData[index]
            let rightPixel = pixelData[index + 1]
            
            dHash <<= 1
            if rightPixel > pixel {
                dHash |= 1
            }
        }
    }
    
    return dHash
}

private func loadCGImage(from url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
        return nil
    }

    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}
