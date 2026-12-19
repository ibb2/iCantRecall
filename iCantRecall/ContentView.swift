//
//  ContentView.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI
import AppKit
import ImageIO
import ScreenCaptureKit
public import Combine

struct ContentView: View {
    @Binding var pause: Bool
    let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    
    var body: some View {
        VStack {
            Button("Take a screenshot") {
                Task {
                   await snap()
                }
            }
            Button("Paused: \(pause)"){
                pause = !pause
            }
            .onReceive(timer) { input in
                if (!pause) {
                    Task {
                        if (!pause) {
                            await snap()
                        }
                    }
                }
            }
        }
        .padding()
    }
    
    private func snap() async {
        do {
            let configuration = SCScreenshotConfiguration()
            let iCantRecallDir = URL.applicationSupportDirectory.appending(path: "iCantRecall/Screenshots", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: iCantRecallDir, withIntermediateDirectories: true)
            let currentURL = iCantRecallDir.appending(path: "\(UUID().uuidString).png")
            // ScreenCaptureKit appends its own filename when given an output directory.
            configuration.fileURL = nil
            
            let availableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = availableContent.displays.first else {
                print("no display available")
                return
            }
            
            let filter = SCContentFilter(display: display, including: availableContent.applications.filter({$0.bundleIdentifier != Bundle.main.bundleIdentifier }), exceptingWindows: [])

            let screenshotManager = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            if let screenshot = screenshotManager.sdrImage {
                let files = try FileManager.default.contentsOfDirectory(
                    at: iCantRecallDir, includingPropertiesForKeys: [.creationDateKey]
                )
                let previousURL = files
                    .filter { $0.pathExtension.lowercased() == "png" }
                    .max {
                        let first = try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate
                        let second = try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate
                        return (first ?? .distantPast) < (second ?? .distantPast)
                    }

                if let previousURL, let previousImage = loadCGImage(from: previousURL),
                   await isDuplicate(firstImage: screenshot, secondImage: previousImage) {
                    print("Skipped duplicate screenshot")
                    return
                }

                guard let png = NSBitmapImageRep(cgImage: screenshot).representation(using: .png, properties: [:]) else {
                    print("Screenshot failed to encode as PNG")
                    return
                }
                try png.write(to: currentURL, options: .atomic)
                print("Screenshot saved to \(currentURL.path(percentEncoded: false))")
            } else {
                print("Capture returned no SDR image")
            }
        } catch {
            print("Screenshot failed: \(error)")
        }
    }
    
    private func isDuplicate(firstImage: CGImage, secondImage: CGImage) async -> Bool {
        // Determines whether a screenshot is different enough from the last one to be worth saving.
        
        guard let firstImageDHash = dHash(image: firstImage),
              let secondImageDHash = dHash(image: secondImage) else {
            return false
        }

        let hDistance = calcHammingDistance(dHash1: firstImageDHash, dHash2: secondImageDHash)
        
        if hDistance <= 10 {
            print("Screenshots are too similar")
            return true
        } else {
            print("Screenshots are very different")
            return false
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
    
    private func calcHammingDistance(dHash1: Int64,dHash2: Int64) -> Int {
        // Function to calculate the hamming distance between 2 dHashes.
        // This is amount of different values in both hashes
                
        return (dHash1 ^ dHash2).nonzeroBitCount
    }
    
    func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

#Preview {
    
    @Previewable @State var pause = false
    ContentView(pause: $pause)
}
