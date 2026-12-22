import SwiftUI

struct Menubar: View {
    let capture: ScreenCapture
    @State private var latestURL: URL?
    @State private var isTranscribing = false

    var body: some View {
        VStack(spacing: 12) {
            Text("Latest screenshot")
                .font(.headline)

            Group {
                if let latestURL {
                    CaptureImage(url: latestURL, pixels: 640)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("No screenshot available")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 320, height: 200)

            VStack(spacing: 6) {
                Button {
                    Task { await capture.snap(requestAccess: true) }
                } label: {
                    Label("Take a screenshot", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }

                Button {
                    capture.togglePause()
                } label: {
                    Label(capture.isPaused ? "Resume capture" : "Pause capture",
                          systemImage: capture.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 8)

            Button {
                isTranscribing = true
                Task {
                    defer { isTranscribing = false }
                    do {
                        let database = try AppDatabase.shared.get()
                        try await database.backfillTranscripts()
                    } catch {
                        print("Failed to process existing screenshots: \(error)")
                    }
                }
            } label: {
                Text(isTranscribing ? "Extracting text…" : "Extract text from existing screenshots")
                    .frame(maxWidth: .infinity)
            }
            .disabled(isTranscribing)
        }
        .buttonSizing(.flexible)
        .frame(width: 320)
        .padding(10)
        .task(id: capture.lastCapture) {
            do {
                let database = try AppDatabase.shared.get()
                latestURL = try database.latestScreenshot()?.url
            } catch {
                latestURL = nil
                print("Failed to load latest screenshot: \(error)")
            }
        }
    }
}

#Preview {
    Menubar(capture: ScreenCapture(automaticallyCapture: false))
}
