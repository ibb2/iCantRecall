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
        WindowGroup {
            ContentView(capture: capture)
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("", systemImage: !capture.isPaused ? "eyes" : "eyebrow") {
            Menubar(capture: capture)
        }
        .menuBarExtraStyle(.window)
    }
}
