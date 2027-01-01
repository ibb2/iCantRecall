//
//  ApplicationMonitor.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 31/12/2026.
//

import Foundation
import AppKit
import ApplicationServices

struct Application {
    let application: String
    let bundleIdentifier: String
    let pid: pid_t
    let icon: NSImage?
    let windowTitle: String
    let windowPosition: CGPoint?
    let windowSize: CGSize?
    let websiteUrl: String?
    let websiteDomain: String?
    let documentPath: String?
    let displayId: Int
    let capturedAt: String
    let lastSeenAt: String
}

class ApplicationMonitor {
    // TODO: Handle/Support multiple displays. Right now this assumes 1 display and laptop.

    private var activeApplication: Application?
    private var requestedXcodeAccess = false

    func active(excluding excludedIDs: Set<String>) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let identifier = app.bundleIdentifier,
              identifier != Bundle.main.bundleIdentifier,
              !excludedIDs.contains(identifier) else {
            activeApplication = nil
            return
        }
        let window = windowInfo(for: app)
        if let title = window?.title, title != activeApplication?.windowTitle || app.processIdentifier != activeApplication?.pid {
            print("\(app.localizedName ?? identifier) — \(title)")
        }
        let now = Date.now.ISO8601Format()

        activeApplication = Application(
            application: app.localizedName ?? "Unknown",
            bundleIdentifier: app.bundleIdentifier ?? "",
            pid: app.processIdentifier,
            icon: app.icon,
            windowTitle: window?.title ?? "",
            windowPosition: window?.position,
            windowSize: window?.size,
            websiteUrl: "",
            websiteDomain: "",
            documentPath: window?.document,
            displayId: 1,
            capturedAt: now,
            lastSeenAt: now
        )
    }

    private struct WindowInfo {
        let title: String?
        var position: CGPoint?
        var size: CGSize?
        let document: String?
    }

    private func windowInfo(for application: NSRunningApplication) -> WindowInfo? {
        let pid = application.processIdentifier
        var options: [String: Any] = [:]
        if #available(macOS 27.3, *) {
            guard let identifier = application.bundleIdentifier else { return nil }
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = identifier
        }
        // Prompt once for Xcode. Recheck on each capture because approval is asynchronous.
        let prompt = application.bundleIdentifier == "com.apple.dt.Xcode" && !requestedXcodeAccess
        if prompt { requestedXcodeAccess = true }
        options[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] = prompt
        guard AXIsProcessTrustedWithOptions(options as CFDictionary) else {
            if prompt {
                print("Waiting for permission to read Xcode windows in System Settings → Privacy & Security.")
            }
            return nil
        }

        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
            guard error == .success else {
                if name == kAXFocusedWindowAttribute {
                    print("Focused window unavailable for PID \(pid), AXError \(error.rawValue)")
                }
                return nil
            }
            return value
        }

        let app = AXUIElementCreateApplication(pid)
        guard let focused = attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let window = focused as! AXUIElement
        var info = WindowInfo(
            title: attribute(window, kAXTitleAttribute) as? String,
            document: attribute(window, kAXDocumentAttribute) as? String
        )

        var position = CGPoint.zero
        if let value = attribute(window, kAXPositionAttribute),
           CFGetTypeID(value) == AXValueGetTypeID(),
           AXValueGetValue(value as! AXValue, .cgPoint, &position) {
            info.position = position
        }

        var size = CGSize.zero
        if let value = attribute(window, kAXSizeAttribute),
           CFGetTypeID(value) == AXValueGetTypeID(),
           AXValueGetValue(value as! AXValue, .cgSize, &size) {
            info.size = size
        }
        return info
    }
}
