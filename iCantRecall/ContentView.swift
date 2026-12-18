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
public import Combine

struct ContentView: View {
    @State private var screenshot: CGImage? = nil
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
    
    @Previewable @State var pause = false
    ContentView(pause: $pause)
}
