import SwiftUI

typealias Capture = AppDatabase.Screenshot

struct Timeline: View {
    let capture: ScreenCapture
    let showSearch: () -> Void

    private enum Layout: String {
        case ruler, thumbnails
    }

    @AppStorage("timelineLayout") private var layout: Layout = .ruler

    // Keep indices stable when new captures arrive. The ruler displays newest first.
    @State private var history: [Capture] = []
    @State private var selection = 0
    @State private var scrubIndex: Int?
    private var displayedIndex: Int { scrubIndex ?? selection }
    @State private var expanded = false
    @State private var zoomed = false
    @State private var loaded = false
    @State private var errorMessage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            WindowBackground()
            if let selected = history[safe: displayedIndex] {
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
                    timestamp
                    stack
                    controls
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, layout == .ruler && !history.isEmpty ? 0 : 18)
            if expanded {
                preview
            }
        }
        .toolbar { timelineToolbar }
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

    @ToolbarContentBuilder
    private var timelineToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("Back", systemImage: "chevron.backward", action: showSearch)
                .keyboardShortcut("[")
                .help("Back to search")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            CaptureControls(capture: capture)
        }
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Jump to Latest", systemImage: "backward.end.fill") {
                select(history.count - 1)
            }
            .help("Jump to latest")
            .disabled(selection >= history.count - 1)
            Button("Newer", systemImage: "chevron.left") { select(selection + 1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .help("Newer")
                .disabled(selection >= history.count - 1)
            Button("Older", systemImage: "chevron.right") { select(selection - 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .help("Older")
                .disabled(selection == 0)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        if expanded {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(zoomed ? "Fit to window" : "Actual size",
                       systemImage: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") {
                    zoomed.toggle()
                }
                Button("Close", systemImage: "xmark") { expanded = false }
                    .keyboardShortcut(.cancelAction)
            }
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Timeline", selection: $layout) {
                        Text("Time ruler").tag(Layout.ruler)
                        Text("Thumbnail strip").tag(Layout.thumbnails)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Timeline layout", systemImage: "rectangle.bottomthird.inset.filled")
                }
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .fixedSize()
                .help("Timeline layout")
            }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass", action: showSearch)
                .keyboardShortcut("f")
                .help("Show search")
        }
    }

    @ViewBuilder
    private var timestamp: some View {
        if let item = history[safe: displayedIndex] {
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
            .frame(height: 58)
        }
    }

    private var stack: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let current = displayedIndex
            let layers = layout == .thumbnails ? 2 : 5
            let lift = min(size.height * 0.16, layout == .thumbnails ? 36 : 84)
            ZStack {
                ForEach(max(0, current - layers)...current, id: \.self) { index in
                    let item = history[index]
                    let depth = CGFloat(current - index)
                    let distance = (1 - pow(0.8, depth)) / (1 - pow(0.8, CGFloat(layers)))
                    CaptureImage(url: item.url, pixels: depth > 2 ? 480 : 2048)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.25)))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 7)
                        .frame(width: size.width * 0.93, height: max(1, size.height - lift - 30))
                        .scaleEffect(pow(0.92, depth), anchor: .top)
                        .offset(y: lift * (0.5 - distance))
                        .opacity(pow(0.64, Double(depth)))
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
        Group {
            switch layout {
            case .ruler:
                HistoryRuler(history: history, selection: selection, scrubIndex: $scrubIndex) { index in
                    guard history.indices.contains(index) else { return }
                    selection = index
                }
            case .thumbnails:
                TimeRuler(history: history, selection: selection, select: select)
            }
        }
        .padding(.horizontal, layout == .thumbnails ? 12 : 0)
        .padding(.vertical, layout == .thumbnails ? 9 : 0)
        .background {
            if layout == .thumbnails {
                Color.clear.glassEffect(in: .rect(cornerRadius: 24))
            }
        }
    }

    private func select(_ index: Int) {
        scrubIndex = nil
        guard history.indices.contains(index), index != selection else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { selection = index }
    }

    private var preview: some View {
        ZStack {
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
        }
        .onDisappear { zoomed = false }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
