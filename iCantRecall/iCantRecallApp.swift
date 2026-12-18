//
//  iCantRecallApp.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI

@main
struct iCantRecallApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        MenuBarExtra("", systemImage: "eye") {
            ContentView()
        }
    }
}
