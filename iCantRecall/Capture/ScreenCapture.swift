//
//  ScreenCapture.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import Observation
import AppKit
import ImageIO
import ScreenCaptureKit

@MainActor
@Observable
final class ScreenCapture {
    private static let exclusionsKey = "excludedApplicationIDs"
    var excludedApplicationIDs: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: ScreenCapture.exclusionsKey) ?? []
    ) {
        didSet {
            guard excludedApplicationIDs != oldValue else { return }
            UserDefaults.standard.set(excludedApplicationIDs.sorted(), forKey: Self.exclusionsKey)
        }
    }

    private(set) var isPaused = true
    @ObservationIgnored private var timer: Task<Void, Never>?
    private(set) var lastCapture: Date?
    private let ocr = OCRService()
    private(set) var lastCaptureImage: CGImage?


    init(automaticallyCapture: Bool = true) {
        guard automaticallyCapture else { return }
        isPaused = !CGPreflightScreenCaptureAccess()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
                guard let self else { return }
                if !self.isPaused {
                    await self.snap(requestAccess: false)
                }
            }
        }
    }

    deinit {
        timer?.cancel()
    }

    func togglePause() {
        if isPaused {
            isPaused = !hasAccess(requestIfNeeded: true)
        } else {
            isPaused = true
        }
    }

    private func hasAccess(requestIfNeeded: Bool) -> Bool {
        CGPreflightScreenCaptureAccess() || (requestIfNeeded && CGRequestScreenCaptureAccess())
    }

    func snap(requestAccess: Bool) async {
        guard hasAccess(requestIfNeeded: requestAccess) else {
            isPaused = true
            return
        }


        do {
            let database = try AppDatabase.shared.get()
            let configuration = SCScreenshotConfiguration()
            configuration.fileURL = nil

            let availableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = availableContent.displays.first else {
                print("no display available")
                return
            }

            let exclusions = excludedApplicationIDs
            let includedApps = availableContent.applications.filter { app in
                app.bundleIdentifier != Bundle.main.bundleIdentifier &&
                    !exclusions.contains(app.bundleIdentifier)
            }
            let filter = SCContentFilter(display: display, including: includedApps, exceptingWindows: [])

            let screenshotManager = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            // Discard screenshots taken with an outdated filter.
            guard exclusions == excludedApplicationIDs else { return }
            if let screenshot = screenshotManager.sdrImage {
                let capturedAt = Date.now
                let hash = dHash(image: screenshot)
                if let hash, try isDuplicate(hash: hash, in: database, capturedAt: capturedAt) {
                    lastCapture = capturedAt
                    print("Skipped duplicate screenshot")
                    return
                }

                guard let png = NSBitmapImageRep(cgImage: screenshot).representation(using: .png, properties: [:]) else {
                    print("Screenshot failed to encode as PNG")
                    return
                }

                let id = try database.saveScreenshot(png: png, hash: hash, capturedAt: capturedAt)
                lastCapture = capturedAt
                lastCaptureImage = screenshot
                Task(priority: .background) {
                    do {
                        let vector = try await ImageEmbedding.shared.encode(screenshot)
                        try await database.saveImageEmbedding(vector, for: id)
                    } catch {
                        print("Failed to embed screenshot \(id): \(error)")
                    }
                }
                do {
                    let text = try await ocr.extractText(screenshot: screenshot)
                    try await database.saveTranscript(text, for: id)
                } catch {
                    print("Failed to transcribe screenshot \(id): \(error)")
                }
            } else {
                print("Capture returned no SDR image")
            }
        } catch let error as SCStreamError where error.code == .userDeclined {
            isPaused = true
        } catch {
            print("Screenshot failed: \(error)")
        }
    }
}

private func isDuplicate(hash: Int64, in database: AppDatabase, capturedAt: Date) throws -> Bool {
    guard let previous = try database.latestScreenshot(),
          FileManager.default.fileExists(atPath: previous.url.path(percentEncoded: false)) else {
        return false
    }

    // Imported screenshots may need their hash calculated once.
    guard let previousHash = previous.hash ?? loadCGImage(from: previous.url).flatMap(dHash) else {
        return false
    }

    let duplicate = (hash ^ previousHash).nonzeroBitCount <= 2

    if duplicate || previous.hash == nil {
        try database.updateScreenshot(url: previous.url, hash: previousHash, seenAt: duplicate ? capturedAt : nil)
    }
    return duplicate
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
