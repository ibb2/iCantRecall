import SwiftUI

typealias Capture = AppDatabase.Screenshot

struct Timeline: View {
    let capture: ScreenCapture

    private enum Layout: String {
        case combined, horizontal, vertical
    }

    @AppStorage("timelineLayout") private var layout: Layout = .combined

    // Keep indices stable when new captures arrive. The ruler displays newest first.
    @State private var history: [Capture] = []
    @State private var selection = 0
    @State private var expanded = false
    @State private var zoomed = false
    @State private var loaded = false
    @State private var errorMessage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(nsColor: .windowBackgroundColor), .indigo.opacity(0.13)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if let selected = history[safe: selection] {
                GeometryReader { proxy in
                    CaptureImage(url: selected.url, pixels: 100)
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .clipped()
                .blur(radius: 90)
                .opacity(0.24)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                header
                if history.isEmpty {
                    Spacer()
                    if let errorMessage {
                        ContentUnavailableView("Couldn’t load screenshots", systemImage: "exclamationmark.triangle",
                                               description: Text(errorMessage))
                    } else if loaded {
                        ContentUnavailableView("No screenshots yet", systemImage: "photo.on.rectangle.angled",
                                               description: Text("Use the camera to take your first screenshot."))
                    } else {
                        ProgressView()
                    }
                    Spacer()
                } else {
                    stack
                        .padding(.horizontal, layout == .horizontal ? 0 : 65)
                        .overlay(alignment: .trailing) {
                            if layout != .horizontal {
                                HistoryRuler(history: history, selection: selection, select: select)
                                    .padding(.vertical, 22)
                                    .padding(.trailing, -20)
                            }
                        }
                    if layout != .vertical { controls }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
            if expanded {
                preview
            }
        }
        .task(id: capture.lastCapture) {
            do {
                let cutoff = history.last?.capturedAt
                let fresh = try await Self.load(since: cutoff)
                guard !Task.isCancelled else { return }
                let initial = history.isEmpty
                if let cutoff {
                    while history.last?.capturedAt == cutoff { history.removeLast() }
                }
                history.append(contentsOf: fresh.reversed())
                if initial { selection = max(0, history.count - 1) }
                loaded = true
                errorMessage = nil
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    @concurrent
    private static func load(since date: Date?) async throws -> [Capture] {
        try AppDatabase.shared.get().allScreenshots(since: date)
    }

    private var header: some View {
        ZStack {
            HStack {
                HStack(spacing: 4) {
                    CaptureControls(capture: capture)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                Menu {
                    Picker("Timeline", selection: $layout) {
                        Text("Both timelines").tag(Layout.combined)
                        Text("Thumbnails only").tag(Layout.horizontal)
                        Text("Vertical only").tag(Layout.vertical)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Timeline layout", systemImage: "rectangle.bottomthird.inset.filled")
                }
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .fixedSize()
                .help("Timeline layout")
                Spacer()
                Button("Jump to Latest", systemImage: "backward.end.fill") {
                    select(history.count - 1)
                }
                .buttonStyle(.glass)
                .disabled(selection >= history.count - 1)
            }
            if let item = history[safe: selection] {
                VStack(spacing: 3) {
                    Text(item.capturedAt, format: .dateTime.weekday(.wide).month(.wide).day().year())
                        .font(.headline)
                    HStack(spacing: 5) {
                        Text(item.capturedAt, format: .dateTime.hour().minute().second())
                        if item.lastSeenAt > item.capturedAt {
                            Text("–")
                            if !Calendar.current.isDate(item.capturedAt, inSameDayAs: item.lastSeenAt) {
                                Text(item.lastSeenAt, format: .dateTime.month().day())
                            }
                            Text(item.lastSeenAt, format: .dateTime.hour().minute().second())
                        }
                    }
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 58)
    }

    private var stack: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                ForEach(max(0, selection - 2)...selection, id: \.self) { index in
                    let item = history[index]
                    let depth = CGFloat(selection - index)
                    CaptureImage(url: item.url, pixels: 2048)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.25)))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 7)
                        .frame(width: size.width * 0.93, height: size.height - 66)
                        .scaleEffect(1 - depth * 0.07, anchor: .top)
                        .offset(y: 18 - depth * 18)
                        .opacity(1 - depth * 0.32)
                        .transition(.scale(scale: 1.06).combined(with: .opacity))
                        .allowsHitTesting(depth == 0)
                        .onTapGesture { expanded = true }
                        .accessibilityLabel("Enlarge screenshot")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { expanded = true }
                        .accessibilityHidden(depth != 0)
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private var controls: some View {
        HStack {
            Button("Newer", systemImage: "chevron.left") { select(selection + 1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(selection == history.count - 1)
            TimeRuler(history: history, selection: selection, select: select)
            Button("Older", systemImage: "chevron.right") { select(selection - 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(selection == 0)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .glassEffect(in: .rect(cornerRadius: 24))
    }

    private func select(_ index: Int) {
        guard history.indices.contains(index), index != selection else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { selection = index }
    }

    private var preview: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            let image = CaptureImage(url: history[selection].url, pixels: nil, actualSize: zoomed)
            if zoomed {
                ScrollView([.horizontal, .vertical]) {
                    image.fixedSize()
                }
                .defaultScrollAnchor(.center)
            } else {
                image.scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { expanded = false }
            }
            HStack {
                Button(zoomed ? "Fit to window" : "Actual size",
                       systemImage: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") {
                    zoomed.toggle()
                }
                Button("Close", systemImage: "xmark") { expanded = false }
                    .keyboardShortcut(.cancelAction)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .padding()
        }
        .onDisappear { zoomed = false }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
