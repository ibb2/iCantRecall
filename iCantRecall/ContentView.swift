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
}

#Preview {
    
    @Previewable @State var pause = false
    ContentView(pause: $pause)
}
