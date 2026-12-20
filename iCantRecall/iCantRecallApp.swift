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
        MenuBarExtra("", systemImage: !capture.isPaused ? "eyes" : "eyebrow") {
            ContentView(capture: capture)
        }
    }
}
