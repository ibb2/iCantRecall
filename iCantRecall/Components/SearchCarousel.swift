import SwiftUI

struct SearchCarousel: View {
    let matches: [AppDatabase.SearchMatch]
    @State private var position: Int? = 0
    @State private var showingDetail = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selection: Int { position ?? 0 }

    var body: some View {
        GeometryReader { bounds in
            let compact = bounds.size.height < 445
            let thumbnailWidth: CGFloat = compact ? 60 : 88
            let stripHeight: CGFloat = matches.count == 1 ? 0 : thumbnailWidth * 0.6 + 24
            let imageHeight = max(1, bounds.size.height - stripHeight - (compact ? 64 : 92))
            let width = min(bounds.size.width * 0.72, imageHeight * 1.6)
            VStack(spacing: compact ? 12 : 20) {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 24) {
                        ForEach(matches.indices, id: \.self) { index in
                            card(index, width: width)
                                .opacity(index == selection ? 1 : 0.52)
                                .scaleEffect(index == selection || reduceMotion ? 1 : 0.95)
                                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selection)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, (bounds.size.width - width) / 2, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne, anchor: .center))
                .scrollPosition(id: $position, anchor: .center)
                .scrollIndicators(.hidden)
                .mask(edgeFade)
                .frame(maxHeight: .infinity)
                if matches.count > 1 {
                    strip(size: thumbnailWidth)
                        .frame(maxWidth: min(860, bounds.size.width - 48))
                }
            }
            .padding(.bottom, compact ? 12 : 24)
        }
        .sheet(isPresented: $showingDetail) {
            SearchDetail(match: matches[selection])
        }
    }

    private var edgeFade: LinearGradient {
        LinearGradient(colors: [.clear, .black, .black, .black, .black, .black, .black, .black, .clear],
                       startPoint: .leading, endPoint: .trailing)
    }

    private func card(_ index: Int, width: CGFloat) -> some View {
        let match = matches[index]
        return Button {
            position = index
            showingDetail = true
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    match.foundLabel
                        .lineLimit(1)
                        .help(match.foundText)
                    Spacer()
                    Text(match.shortDate)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                CaptureImage(url: match.screenshot.url, pixels: 1600)
                    .scaledToFill()
                    .frame(width: width, height: width / 1.6)
                    .clipShape(.rect(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)) }
                    .shadow(color: .black.opacity(0.1), radius: 6, y: 3)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open screenshot")
    }

    private func strip(size: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button("Previous result", systemImage: "chevron.left") { select(selection - 1) }
                .disabled(selection == 0)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(matches.indices, id: \.self) { index in
                            let match = matches[index]
                            Button {
                                select(index)
                            } label: {
                                CaptureImage(url: match.screenshot.url, pixels: 200)
                                    .scaledToFill()
                                    .frame(width: size, height: size * 0.6)
                                    .clipShape(.rect(cornerRadius: 6))
                                    .opacity(selection == index ? 1 : 0.65)
                                    .overlay {
                                        if selection == index {
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(Color.accentColor, lineWidth: 2)
                                                .padding(-3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Result \(index + 1), \(match.shortDate)")
                            .accessibilityAddTraits(selection == index ? .isSelected : [])
                            .help(match.shortDate)
                            .id(index)
                        }
                    }
                    .padding(5)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: CGFloat(matches.count) * (size + 10))
                .frame(height: size * 0.6 + 10)
                .onChange(of: selection) { _, index in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                        reader.scrollTo(index, anchor: .center)
                    }
                }
            }
            Button("Next result", systemImage: "chevron.right") { select(selection + 1) }
                .disabled(selection == matches.count - 1)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func select(_ index: Int) {
        guard matches.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { position = index }
    }
}

private struct SearchDetail: View {
    let match: AppDatabase.SearchMatch
    @Environment(\.dismiss) private var dismiss
    @State private var zoomed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                match.foundLabel.lineLimit(1)
                Text(match.shortDate).foregroundStyle(.secondary).fixedSize()
                Spacer()
                Button(zoomed ? "Fit to window" : "Actual size",
                       systemImage: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") {
                    zoomed.toggle()
                }
                Button("Close", systemImage: "xmark") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            let image = CaptureImage(url: match.screenshot.url, pixels: nil, actualSize: zoomed)
            Group {
                if zoomed {
                    ScrollView([.horizontal, .vertical]) { image.fixedSize() }
                        .defaultScrollAnchor(.center)
                } else {
                    image.scaledToFit().clipShape(.rect(cornerRadius: 14))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 14))
        }
        .padding(20)
        .frame(minWidth: 560, idealWidth: 960, minHeight: 380, idealHeight: 680)
        .presentationSizing(.fitted)
    }
}

private extension AppDatabase.SearchMatch {
    var shortDate: String {
        let date = screenshot.capturedAt
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = "Today"
        } else if calendar.isDateInYesterday(date) {
            day = "Yesterday"
        } else if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            day = date.formatted(.dateTime.day().month(.abbreviated))
        } else {
            day = date.formatted(date: .abbreviated, time: .omitted)
        }
        return day + " · " + date.formatted(date: .omitted, time: .shortened)
    }

    var foundLabel: Text {
        if isVisual { return Text("Looks like \(Text(foundText).bold())") }
        if isSemantic { return Text("Related to \(Text(foundText).bold())") }
        return Text("Found \(Text(foundText).bold())")
    }
}
