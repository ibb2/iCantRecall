import SwiftUI

struct SearchCarousel<Placeholder: View>: View {
    let title: String
    let matches: [AppDatabase.SearchMatch]
    let columns: Int
    let cardWidth: CGFloat
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var position: Int? = 0
    @State private var detail: AppDatabase.SearchMatch?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lastStart: Int { max(0, matches.count - columns) }
    private var start: Int { min(position ?? 0, lastStart) }
    private var imageHeight: CGFloat { (cardWidth - 20) / 1.6 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if lastStart > 0 {
                    Button("Previous \(title.lowercased())", systemImage: "chevron.left") {
                        move(to: max(0, start - columns))
                    }
                    .disabled(start == 0)
                    Button("Next \(title.lowercased())", systemImage: "chevron.right") {
                        move(to: min(lastStart, start + columns))
                    }
                    .disabled(start == lastStart)
                }
            }
            .frame(height: 24)
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.small)

            if matches.isEmpty {
                placeholder()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: imageHeight + 62)
                    .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 18))
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(matches.indices, id: \.self) { index in
                            card(matches[index])
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position, anchor: .leading)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .frame(height: imageHeight + 62)
            }
        }
        .sheet(item: $detail) { match in
            SearchDetail(match: match)
        }
    }

    private func card(_ match: AppDatabase.SearchMatch) -> some View {
        Button {
            detail = match
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    match.foundLabel
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .help(match.foundText)
                    Text(match.shortDate)
                        .font(.caption)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 3)
                .frame(width: cardWidth - 20, alignment: .leading)
                CaptureImage(url: match.screenshot.url, pixels: Int(cardWidth * 2))
                    .scaledToFill()
                    .frame(width: cardWidth - 20, height: imageHeight)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.1)) }
            }
            .padding(10)
            .background(.regularMaterial, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.09)) }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open screenshot")
    }

    private func move(to index: Int) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
            position = index
        }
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
