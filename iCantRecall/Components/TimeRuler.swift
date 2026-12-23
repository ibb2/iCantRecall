import AppKit
import SwiftUI

struct TimeRuler: View {
    let history: [Capture]
    let selection: Int
    let select: (Int) -> Void
    private let stride: CGFloat = 106

    var body: some View {
        GeometryReader { proxy in
            let radius = Int(proxy.size.width / (2 * stride)) + 2
            let lower = max(selection - radius, 0)
            let upper = min(selection + radius, history.count - 1)
            ZStack {
                ForEach(lower...upper, id: \.self) { index in
                    marker(at: index)
                        .offset(x: CGFloat(selection - index) * stride)
                }
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 3, height: 17)
                    .offset(y: -9)
                    .accessibilityHidden(true)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .mask(LinearGradient(colors: [.clear, .black, .black, .black, .black, .black, .black, .black, .clear],
                                 startPoint: .leading, endPoint: .trailing))
            .overlay {
                ScrubSurface(scale: .thumbnails(stride), selection: selection) { index in
                    select(min(max(index, 0), history.count - 1))
                }
            }
        }
        .frame(height: 120)
    }

    private func marker(at index: Int) -> some View {
        let item = history[index]
        let active = index == selection
        let dayStart = index == history.count - 1 ||
            !Calendar.current.isDate(item.capturedAt, inSameDayAs: history[index + 1].capturedAt)
        return VStack(spacing: 5) {
            Text(item.capturedAt, format: .dateTime.weekday(.abbreviated).month().day())
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .opacity(dayStart ? 1 : 0)
            Text(item.capturedAt, format: .dateTime.hour().minute().second())
                .font(.caption.monospacedDigit().weight(active ? .bold : .regular))
                .foregroundStyle(active ? Color.primary : Color.secondary)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(-4...4, id: \.self) { tick in
                    Capsule()
                        .fill(.secondary.opacity(tick == 0 ? 0.8 : 0.35))
                        .frame(width: 1, height: tick == 0 ? 14 : 6)
                        .frame(width: stride / 9)
                }
            }
            CaptureImage(url: item.url, pixels: 200)
                .scaledToFill()
                .frame(width: 88, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .opacity(active ? 1 : 0.68)
                .overlay {
                    if active {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.accentColor, lineWidth: 2)
                            .padding(-3)
                    }
                }
        }
        .frame(width: stride)
        .overlay(alignment: .leading) {
            if dayStart && index < history.count - 1 {
                Divider().frame(height: 92)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.capturedAt.formatted())
        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { select(index) }
    }
}

// AppKit supplies precise two-axis trackpad deltas and momentum events.
struct ScrubSurface: NSViewRepresentable {
    enum Scale {
        case thumbnails(CGFloat)
        case history(lastIndex: Int)
    }

    let scale: Scale
    let selection: Int
    var hover: ((CGFloat?) -> Void)? = nil
    let select: (Int) -> Void

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.ruler = self
    }

    final class Surface: NSView {
        var ruler: ScrubSurface?
        private var dragOrigin = 0
        private var remainder: CGFloat = 0

        private var tracking: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways,
                                      .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseExited(with event: NSEvent) { ruler?.hover?(nil) }

        override func mouseMoved(with event: NSEvent) {
            ruler?.hover?(convert(event.locationInWindow, from: nil).x)
        }

        static func index(at x: CGFloat, width: CGFloat, last: Int) -> Int {
            let fraction = min(1, max(0, x / max(1, width)))
            return last - Int((fraction * CGFloat(last)).rounded())
        }

        override func mouseDown(with event: NSEvent) {
            guard let ruler else { return }
            dragOrigin = ruler.selection
            mouseDragged(with: event)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let ruler else { return }
            let point = convert(event.locationInWindow, from: nil)
            ruler.hover?(bounds.contains(point) ? point.x : nil)
            switch ruler.scale {
            case .thumbnails(let stride):
                ruler.select(dragOrigin - Int(((point.x - bounds.midX) / stride).rounded()))
            case .history(let lastIndex):
                ruler.select(Self.index(at: point.x, width: bounds.width, last: lastIndex))
            }
        }

        override func scrollWheel(with event: NSEvent) {
            guard let ruler else { return }
            if event.phase == .began { remainder = 0 }
            let x = event.scrollingDeltaX
            let y = event.scrollingDeltaY
            let delta = abs(x) > abs(y) ? x : y
            remainder += event.hasPreciseScrollingDeltas ? delta / 48 : delta
            let steps = Int(remainder)
            if steps != 0 {
                remainder -= CGFloat(steps)
                ruler.hover?(nil)
                ruler.select(ruler.selection + steps)
            }
        }
    }
}
