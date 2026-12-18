//
//  ContentView.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI
import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var screenshot: CGImage? = nil
    
    var body: some View {
        VStack {
            Button("Take a screenshot") {
                Task {
                   await snap()
                }
            }
        
        }
        .padding()
    }
    
    private func snap() async {
        do {
            let fullScreenSize = NSScreen.main?.frame.size
            let configuration = SCScreenshotConfiguration()
            let iCantRecallDir = URL.applicationSupportDirectory.appending(path: "iCantRecall/Screenshots", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: iCantRecallDir, withIntermediateDirectories: true)
            configuration.fileURL = iCantRecallDir
            configuration.contentType = UTType.png as UTTypeReference
            
            let availableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = availableContent.displays.first else {
                print("no display available")
                return
            }
            
            let filter = SCContentFilter(display: display, including: availableContent.applications.filter({$0.bundleIdentifier != Bundle.main.bundleIdentifier }), exceptingWindows: [])

            
            let screenshotManager = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            screenshot = screenshotManager.sdrImage
            print("Screenshot destination: \(iCantRecallDir.path())")
        } catch {
            print("Screenshot failed: \(error)")
        }
    }
}

#Preview {
    
    ContentView()
}
