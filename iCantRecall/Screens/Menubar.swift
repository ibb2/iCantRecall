import SwiftUI

struct Menubar: View {
    let capture: ScreenCapture
    @Environment(\.openWindow) private var openWindow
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

            Button {
                NSApp.activate()
                openWindow(id: "main")
            } label: {
                Label("Open iCantRecall", systemImage: "macwindow")
                    .frame(maxWidth: .infinity)
            }

            CaptureWarning(capture: capture)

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

                Menu {
                    ForEach([30, 60, 120, 360], id: \.self) { minutes in
                        Button {
                            capture.pause(until: Date.now.addingTimeInterval(TimeInterval(minutes * 60)))
                        } label: {
                            Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .wide))
                        }
                    }
                    Button("Until tomorrow") {
                        if let today = Calendar.current.dateInterval(of: .day, for: .now) {
                            capture.pause(until: today.end)
                        }
                    }
                } label: {
                    Label("Pause for…", systemImage: "timer")
                        .frame(maxWidth: .infinity)
                }
                .disabled(capture.isPaused && capture.pausedUntil == nil)

                if let deadline = capture.pausedUntil {
                    HStack(spacing: 4) {
                        Text("Resumes in")
                        Text(timerInterval: min(Date.now, deadline)...deadline, countsDown: true)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            .disabled(capture.isSuspended)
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
