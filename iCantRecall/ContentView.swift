import SwiftUI

struct ContentView: View {
    let capture: ScreenCapture

    @State private var showingTimeline = false
    @State private var search = HomeSearch()

    var body: some View {
        Group {
            if showingTimeline {
                Timeline(capture: capture) { showingTimeline = false }
            } else {
                SearchHome(search: $search)
                    .toolbar {
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) {
                            Button("Timeline", systemImage: "rectangle.stack") {
                                showingTimeline = true
                            }
                            .help("Show timeline")
                        }
                    }
            }
        }
        .safeAreaInset(edge: .top) {
            CaptureWarning(capture: capture)
                .padding(.horizontal)
        }
        .frame(minWidth: 680, minHeight: 520)
    }
}

struct CaptureWarning: View {
    let capture: ScreenCapture

    var body: some View {
        if let message = capture.captureError {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

struct WindowBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(nsColor: .windowBackgroundColor), .indigo.opacity(0.13)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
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
        .disabled(capture.isSuspended)
        .help("Take a screenshot")

        Button {
            capture.togglePause()
        } label: {
            Label(capture.isPaused ? "Resume capture" : "Pause capture",
                  systemImage: capture.isPaused ? "play.fill" : "pause.fill")
        }
        .disabled(capture.isSuspended)
        .help(capture.isPaused ? "Resume capture" : "Pause capture")
    }
}

#Preview {
    ContentView(capture: ScreenCapture(automaticallyCapture: false))
}

#Preview {
    CaptureControls(capture: ScreenCapture(automaticallyCapture: false))
}
