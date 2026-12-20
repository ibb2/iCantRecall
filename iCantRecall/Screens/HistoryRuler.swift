import SwiftUI

/// The full history runs from newest on the left to oldest on the right.
struct HistoryRuler: View {
    let history: [Capture]
    let selection: Int
    let select: (Int) -> Void
    @State private var hoverX: CGFloat?

    private var last: Int { history.count - 1 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let position = width * CGFloat(last - selection) / CGFloat(max(1, last))
            let focus = hoverX ?? position

            Canvas { context, size in
                // Bound the number of marks by the available space.
                let intervals = min(last, max(1, Int(width / 8)))
                for tick in 0...intervals {
                    let x = width * CGFloat(tick) / CGFloat(max(1, intervals))
                    let proximity = max(0, 1 - abs(x - focus) / 74)
                    let major = tick.isMultiple(of: 5) || tick == intervals
                    let height = (major ? 10.0 : 5.0) + 13 * proximity * proximity
                    let thickness = 1 + 4 * proximity * proximity
                    let rect = CGRect(x: x - thickness / 2, y: size.height - height,
                                      width: thickness, height: height)
                    context.fill(Path(rect), with: .color(.primary.opacity(major ? 0.48 : 0.28)))
                }
            }
            .overlay(alignment: .bottomLeading) {
                Rectangle().fill(.red).frame(width: 5, height: 25)
                    .offset(x: position - 2.5)
            }
            .overlay {
                ScrubSurface(scale: .history(lastIndex: last), selection: selection, hover: { hoverX = $0 }) {
                    select(min(last, max(0, $0)))
                }
            }
            .overlay(alignment: .topLeading) {
                if let hoverX {
                    let index = ScrubSurface.Surface.index(at: hoverX, width: width, last: last)
                    preview(history[index])
                        .offset(x: min(max(hoverX - 108, 0), width - 216), y: -166)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 36)
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screenshot history")
        .accessibilityValue(history[selection].capturedAt.formatted())
        .accessibilityAdjustableAction { direction in
            select(selection + (direction == .increment ? 1 : -1))
        }
    }

    private func preview(_ item: Capture) -> some View {
        VStack(spacing: 6) {
            CaptureImage(url: item.url, pixels: 400)
                .id(item.id)
                .scaledToFit()
                .frame(width: 200, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.capturedAt, format: .dateTime.month().day().hour().minute().second())
                .font(.caption.monospacedDigit().weight(.medium))
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
    }
}
