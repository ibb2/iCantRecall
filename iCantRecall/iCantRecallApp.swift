//
//  iCantRecallApp.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI

@main
struct iCantRecallApp: App {
    
    @State private var pause = false
    
    var body: some Scene {
        WindowGroup {
            ContentView(pause: $pause)
        }
        MenuBarExtra("", systemImage: "eye") {
            ContentView(pause: $pause)
        }
    }
}
