import SwiftUI

struct ContentView: View {
    let capture: ScreenCapture

    var body: some View {
        Timeline(capture: capture)
            .frame(minWidth: 680, minHeight: 520)
    }
}

struct CaptureControls: View {
    let capture: ScreenCapture

    var body: some View {
        Button {
            Task { await capture.snap(requestAccess: true) }
        } label: {
            Label("Take a screenshot", systemImage: "camera")
        }
        .help("Take a screenshot")

        Button {
            capture.togglePause()
        } label: {
            Label(capture.isPaused ? "Resume capture" : "Pause capture",
                  systemImage: capture.isPaused ? "play.fill" : "pause.fill")
        }
        .help(capture.isPaused ? "Resume capture" : "Pause capture")
    }
}

#Preview {
    ContentView(capture: ScreenCapture(automaticallyCapture: false))
}
