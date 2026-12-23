import AppKit
import SwiftUI

// Keep AppKit's blinking caret and use the field editor's actual insertion
// position so the glow follows selection changes and horizontal scrolling.
struct SearchCaretGlow: NSViewRepresentable {
    func makeNSView(context: Context) -> GlowView { GlowView() }
    func updateNSView(_ view: GlowView, context: Context) {
        view.caretColor = context.environment.colorScheme == .dark ? .white : .black
        view.refresh()
    }

    final class GlowView: NSView {
        var caretColor: NSColor = .black {
            didSet {
                glow.colors = [NSColor.systemOrange.cgColor, caretColor.cgColor, NSColor.systemCyan.cgColor]
            }
        }

        private weak var editor: NSTextView?
        private var originalColor: NSColor?
        private let glow = CAGradientLayer()

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            let center = NotificationCenter.default
            center.removeObserver(self)
            reset()
            guard let newWindow else { return }

            wantsLayer = true
            clipsToBounds = false
            glow.opacity = 0.65
            glow.cornerRadius = 2
            glow.filters = [CIFilter(name: "CIGaussianBlur", parameters: ["inputRadius": 4])!]
            layer?.addSublayer(glow)

            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                center.addObserver(self, selector: #selector(refresh), name: name, object: newWindow)
            }
            for name in [NSText.didBeginEditingNotification, NSTextView.didChangeSelectionNotification,
                         NSText.didChangeNotification, NSText.didEndEditingNotification] {
                center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
            }
        }

        override func layout() {
            super.layout()
            refresh()
        }

        private func reset() {
            editor?.insertionPointColor = originalColor
            editor = nil
            glow.isHidden = true
        }

        @objc func refresh() {
            guard let window, window.isKeyWindow, let text = window.firstResponder as? NSTextView,
                  convert(text.bounds, from: text).intersects(bounds) else {
                reset()
                return
            }
            if editor !== text {
                reset()
                editor = text
                originalColor = text.insertionPointColor
            }
            if text.insertionPointColor != caretColor { text.insertionPointColor = caretColor }
            let selection = text.selectedRange()
            guard selection.length == 0, !text.hasMarkedText() else {
                glow.isHidden = true
                return
            }
            let rect = text.firstRect(forCharacterRange: selection, actualRange: nil)
            let x = convert(window.convertFromScreen(rect), from: nil).midX
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            glow.isHidden = x < -2 || x > bounds.width + 2
            glow.frame = CGRect(x: x - 2, y: 0, width: 4, height: bounds.height)
            CATransaction.commit()
        }
    }
}
