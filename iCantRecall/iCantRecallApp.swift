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

    var body: some Scene {
        Window("iCantRecall", id: "main") {
            ContentView(capture: capture)
                .task(priority: .background) {
                    do {
                        try await AppDatabase.shared.get().backfillImageEmbeddings()
                    } catch {
                        if !Task.isCancelled { print("Image indexing failed: \(error)") }
                    }
                }
                .task(priority: .background) {
                    do {
                        try await AppDatabase.shared.get().backfillEmbeddings()
                    } catch {
                        if !Task.isCancelled { print("Semantic indexing failed: \(error)") }
                    }
                }
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("", systemImage: !capture.isPaused ? "eyes" : "eyebrow") {
            Menubar(capture: capture)
        }
        .menuBarExtraStyle(.window)
        
        #if os(macOS)
        Settings {
            SettingsPage(capture: capture)
        }
        #endif

    }
}
