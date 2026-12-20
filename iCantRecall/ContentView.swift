//
//  ContentView.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 18/12/2026.
//

import SwiftUI

struct ContentView: View {
    let capture: ScreenCapture

    var body: some View {
        VStack {
            Timeline(captureCount: capture.timeStamp.count)
            Button("Take a screenshot") {
                Task {
                    await capture.snap(requestAccess: true)
                }
            }
            Button {
                capture.togglePause()
            } label: {
                if capture.isPaused {
                    Text("Resume capture")
                } else {
                    Text("Pause capture")
                }
            }
        }
        .padding()
    }
}

#Preview {
    ContentView(capture: ScreenCapture(automaticallyCapture: false))
}
