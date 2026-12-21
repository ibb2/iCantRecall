//
//  iCantRecallApp.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI

@main
struct iCantRecallApp: App {
    @State private var capture = ScreenCapture()

    @State private var isTranscribing = false

    var body: some Scene {
        WindowGroup {
            ContentView(capture: capture)
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("", systemImage: !capture.isPaused ? "eyes" : "eyebrow") {
            CaptureControls(capture: capture)
            Button(isTranscribing ? "Extracting text…" : "Extract text from existing screenshots") {
                isTranscribing = true
                Task {
                    defer { isTranscribing = false }
                    do {
                        let database = try AppDatabase.shared.get()
                        try await database.backfillTranscripts()
                    } catch {
                        print("Failed to process existing screenshots: \(error)")
                    }
                }
            }
            .disabled(isTranscribing)
        }
    }
}
