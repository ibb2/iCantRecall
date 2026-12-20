import SwiftUI

/// A compact overview of the entire archive, with the latest capture at the bottom.
struct HistoryRuler: View {
    let history: [Capture]
    let selection: Int
    let select: (Int) -> Void
    @State private var hoverY: CGFloat?

    private var last: Int { history.count - 1 }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let position = last > 0 ? height * CGFloat(selection) / CGFloat(last) : height
            let focus = hoverY ?? position
            let index = Int((min(1, max(0, focus / max(height, 1))) * CGFloat(last)).rounded())

            ZStack(alignment: .trailing) {
                Canvas { context, size in
                    // Bound drawing work by the window height even for very long histories.
                    let intervals = min(last, max(1, Int(height / 9)))
                    for tick in 0...intervals {
                        let y = intervals == 0 ? height : height * CGFloat(tick) / CGFloat(intervals)
                        let proximity = max(0, 1 - abs(y - focus) / 75)
                        let major = tick.isMultiple(of: 5) || tick == intervals
                        let width = (major ? 18.0 : 9.0) + 19 * proximity * proximity
                        let thickness = 1.5 + 5 * proximity * proximity
                        let rect = CGRect(x: size.width - width, y: y - thickness / 2,
                                          width: width, height: thickness)
                        context.fill(Path(rect), with: .color(.primary.opacity(major ? 0.46 : 0.24)))
                    }
                }
                Rectangle()
                    .fill(Color.red)
                    .frame(width: 44, height: 7)
                    .offset(y: position - height / 2)
                if let hoverY {
                    Text(history[index].capturedAt, format: .dateTime.month().day().hour().minute().second())
                        .font(.caption.monospacedDigit().weight(.medium))
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassEffect()
                        .offset(x: -50, y: hoverY - height / 2)
                        .allowsHitTesting(false)
                } else if selection == last {
                    Text("Latest")
                        .font(.caption.bold())
                        .foregroundStyle(.red)
                        .fixedSize()
                        .offset(x: -50, y: height / 2)
                }
                ScrubSurface(scale: .vertical(lastIndex: last), selection: selection) { index in
                    select(min(last, max(0, index)))
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): hoverY = point.y
                    case .ended: hoverY = nil
                    }
                }
            }
        }
        .frame(width: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screenshot history")
        .accessibilityValue(history[selection].capturedAt.formatted())
        .accessibilityAdjustableAction { direction in
            select(selection + (direction == .increment ? 1 : -1))
        }
    }
}
