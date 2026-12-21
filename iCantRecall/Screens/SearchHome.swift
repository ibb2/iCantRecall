import SwiftUI

struct HomeSearch {
    var query = ""
    // var application: String?
    // var date: String?
    // var contentType: String?

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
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
            VStack(spacing: 36) {
                if !searching {
                    greeting.transition(.opacity)
                }
                searchField
                // if searching {
                //     filters.padding(.leading, 12).transition(.opacity)
                // }
            }
            .frame(width: min(600, bounds.size.width - 88))
            .position(x: bounds.size.width / 2, y: searching ? 112 : bounds.size.height / 2)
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

            TextField("Search your history", text: $search.query)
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
