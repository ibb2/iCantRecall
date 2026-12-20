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
            Timeline()
            Button("Take a screenshot") {
                Task {
                    await capture.snap()
                }
            }
            Button {
                capture.isPaused.toggle()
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
