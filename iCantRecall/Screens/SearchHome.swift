import SwiftUI

nonisolated enum SearchMode {
    case all, semantic, visual
}

struct HomeSearch {
    var query = ""
    var mode = SearchMode.all
    // var application: String?
    // var date: String?
    // var contentType: String?

    var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isSearching: Bool { !searchTerm.isEmpty }
}

struct SearchHome: View {
    @Binding var search: HomeSearch

    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.colorScheme) private var colorScheme

    private var illuminated: Bool { colorScheme == .dark && focused && windowState != .inactive }

    var body: some View {
        GeometryReader { bounds in
            let searching = search.isSearching
            VStack(spacing: searching ? 20 : 36) {
                if !searching {
                    greeting.transition(.opacity)
                }
                searchField
                    .frame(width: min(600, bounds.size.width - 88))
                if searching {
                    SearchResults(query: search.searchTerm, mode: search.mode)
                        .id(search.mode)
                        .id(search.searchTerm)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                // if searching {
                //     filters.padding(.leading, 12).transition(.opacity)
                // }
            }
            .padding(.top, searching ? 66 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: searching ? .top : .center)
            .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: searching)
        }
        .ignoresSafeArea(edges: .top)
        .background {
            WindowBackground()
                .onTapGesture { focused = false }
        }
        .onAppear { focused = true }
        // .onChange(of: search.isSearching) { _, searching in
        //     if !searching {
        //         search.application = nil
        //         search.date = nil
        //         search.contentType = nil
        //     }
        // }
    }

    private var greeting: some View {
        VStack(spacing: 5) {
            Text("Good morning")
                .font(.system(size: 32, weight: .semibold))
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Button("Focus search", systemImage: "magnifyingglass") {
                focused = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .keyboardShortcut("f")

            TextField("Search text or describe a screenshot", text: $search.query)
                .textFieldStyle(.plain)
                .focused($focused)
                .background {
                    if focused {
                        SearchCaretGlow().allowsHitTesting(false)
                    }
                }
                .onExitCommand {
                    if search.query.isEmpty {
                        focused = false
                    } else {
                        search = HomeSearch()
                    }
                }

            if !search.query.isEmpty {
                Picker("Search mode", selection: $search.mode) {
                    Text("All").tag(SearchMode.all)
                    Text("Semantic").tag(SearchMode.semantic)
                    Text("Visual").tag(SearchMode.visual)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .controlSize(.small)
                .help("All combines text and images. Semantic searches related text. Visual searches image content.")
                Button("Clear search", systemImage: "xmark.circle.fill") {
                    search = HomeSearch()
                    focused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
            } else if !focused {
                Text("⌘F")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 22))
        .padding(.horizontal, 24)
        .frame(height: search.isSearching ? 54 : 68)
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .background {
            Color.clear.glassEffect(.regular, in: Capsule())
            if colorScheme == .dark {
                Capsule()
                    .fill(LinearGradient(colors: [.black.opacity(0.98), .black.opacity(0.8)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(colors: [.clear, .clear, .white.opacity(0.28)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.75
                        )
                        .shadow(color: .white.opacity(illuminated ? 0.8 : 0), radius: 4)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: illuminated)
                    }
            }
        }
        .shadow(color: .black.opacity(0.07), radius: 10, y: 5)
    }

    // private var filters: some View {
    //     HStack(spacing: 7) {
    //         filter("Application", icon: "square.grid.2x2", selection: $search.application,
    //                options: ["Finder", "Mail", "Messages", "Notes", "Safari"])
    //         filter("Date", icon: "calendar", selection: $search.date,
    //                options: ["Today", "Yesterday", "Last 7 days", "Last 30 days"])
    //         filter("Content type", icon: "doc.on.doc", selection: $search.contentType,
    //                options: ["Text", "Images", "Documents", "Web pages"])
    //     }
    // }

    // private func filter(_ title: String, icon: String, selection: Binding<String?>,
    //                     options: [String]) -> some View {
    //     Menu {
    //         Picker(title, selection: selection) {
    //             Text("Any").tag(String?.none)
    //             ForEach(options, id: \.self) { option in
    //                 Text(option).tag(Optional(option))
    //             }
    //         }
    //         .pickerStyle(.inline)
    //     } label: {
    //         HStack(spacing: 6) {
    //             Image(systemName: icon)
    //             Text(selection.wrappedValue ?? title)
    //             Image(systemName: "chevron.down").font(.caption2.bold())
    //         }
    //         .font(.body.weight(.medium))
    //         .foregroundStyle(selection.wrappedValue == nil ? Color.secondary : Color.accentColor)
    //     }
    //     .menuStyle(.borderlessButton)
    //     .menuIndicator(.hidden)
    //     .fixedSize()
    //     .padding(.horizontal, 14)
    //     .frame(height: 28)
    //     .background(.quaternary.opacity(0.65), in: Capsule())
    //     .accessibilityLabel(title)
    //     .accessibilityValue(selection.wrappedValue ?? "Any")
    // }
}

private struct SearchResults: View {
    let query: String
    let mode: SearchMode

    var body: some View {
        GeometryReader { bounds in
            let inset: CGFloat = bounds.size.width < 800 ? 24 : 40
            let width = bounds.size.width - inset * 2
            // Reserve both headers, captions and margins before fitting the 16:10 images.
            let availableHeight = (bounds.size.height - 40) / 2 - 32 - 62
            let target = min(350, max(160, availableHeight * 1.6 + 20))
            let columns = max(2, Int(ceil((width + 12) / (target + 12))))
            let cardWidth = (width + 12) / CGFloat(columns) - 12
            ScrollView {
                VStack(spacing: 20) {
                    if mode != .visual {
                        SearchRow(query: query, kind: mode == .semantic ? .semantic : .text,
                                  columns: columns, cardWidth: cardWidth)
                    }
                    if mode != .semantic {
                        SearchRow(query: query, kind: .visual(minimumSimilarity: mode == .all ? 0.21 : -1),
                                  columns: columns, cardWidth: cardWidth)
                    }
                }
                .padding(.horizontal, inset)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        }
    }
}

private struct SearchRow: View {
    enum Kind {
        case text, semantic, visual(minimumSimilarity: Double)

        var title: String {
            switch self {
            case .text: "Text matches"
            case .semantic: "Semantic matches"
            case .visual: "Visual matches"
            }
        }
    }

    let query: String
    let kind: Kind
    let columns: Int
    let cardWidth: CGFloat

    private enum SearchState {
        case loading
        case loaded([AppDatabase.SearchMatch], indexed: Int? = nil)
        case unavailable
        case failed
    }

    @State private var state: SearchState = .loading

    var body: some View {
        SearchCarousel(title: kind.title, matches: matches, columns: columns, cardWidth: cardWidth) {
            switch state {
            case .loading:
                ProgressView().controlSize(.small)
            case .failed:
                Text("Couldn’t load these matches.")
            case .unavailable:
                Text("The English sentence model couldn’t process this search.")
            case .loaded(_, .some(0)):
                Text("No screenshots indexed for semantic search yet.")
            case .loaded:
                Text("No matching screenshots")
            }
        }
        .task {
            do {
                try await Task.sleep(for: .milliseconds(200))
                let result = try await Self.load(query, kind: kind)
                try Task.checkCancellation()
                state = result
            } catch {
                if !Task.isCancelled { state = .failed }
            }
        }
    }

    private var matches: [AppDatabase.SearchMatch] {
        if case .loaded(let matches, _) = state { return matches }
        return []
    }

    @concurrent
    private static func load(_ query: String, kind: Kind) async throws -> SearchState {
        let database = try AppDatabase.shared.get()
        switch kind {
        case .text: return .loaded(try database.textSearch(query: query))
        case .visual(let minimum):
            return .loaded(try await database.visualSearch(query: query, minimumSimilarity: minimum))
        case .semantic: break
        }
        switch try database.semanticSearch(query: query) {
        case .unavailable: return .unavailable
        case .matches(let matches, let indexed): return .loaded(matches, indexed: indexed)
        }
    }
}

#Preview("Search") {
    @Previewable @State var search = HomeSearch()
    SearchHome(search: $search)
        .frame(width: 1080, height: 760)
}

#Preview("Minimum window") {
    @Previewable @State var search = HomeSearch(query: "Meeting notes")
    SearchHome(search: $search)
        .frame(width: 680, height: 520)
}
