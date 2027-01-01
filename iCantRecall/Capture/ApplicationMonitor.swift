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
    var displayId: Int
    let capturedAt: String
    let lastSeenAt: String
}

class ApplicationMonitor {
    // TODO: Handle/Support multiple displays. Right now this assumes 1 display and laptop.

    private var activeApplication: Application?
    private var requestedAccess: Set<String> = []
    private var previouslyActiveApplication: Application?
    
    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "company.thebrowser.dia",
        "org.mozilla.firefox", "app.zen-browser.zen", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"
    ]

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
            websiteUrl: window?.website?.absoluteString,
            websiteDomain: window?.website?.host,
            documentPath: window?.document,
            displayId: 1,
            capturedAt: now,
            lastSeenAt: now
        )
    }
    
    func update() {
        if self.activeApplication?.bundleIdentifier != previouslyActiveApplication?.bundleIdentifier || previouslyActiveApplication == nil {
            previouslyActiveApplication = activeApplication
        }
    }

    
    func getCurrentActiveApplication() -> Application? {
        guard let activeApp = self.activeApplication else { return nil }
        return activeApp
    }
    
    func getPreviouslyActiveApplication() -> Application? {
        guard let previouslyActiveApp = self.previouslyActiveApplication else {return nil}
        return previouslyActiveApp
    }

    private struct WindowInfo {
        let title: String?
        var position: CGPoint?
        var size: CGSize?
        let document: String?
        var website: URL?
    }

    private func windowInfo(for application: NSRunningApplication) -> WindowInfo? {
        guard let identifier = application.bundleIdentifier else { return nil }
        let isBrowser = Self.browsers.contains(identifier)
        let pid = application.processIdentifier
        var options: [String: Any] = [:]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = identifier
        }
        // Request access once per app and recheck on each capture.
        let prompt = (isBrowser || identifier == "com.apple.dt.Xcode") && requestedAccess.insert(identifier).inserted
        options[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] = prompt
        guard AXIsProcessTrustedWithOptions(options as CFDictionary) else {
            if prompt {
                print("Waiting for permission to read \(application.localizedName ?? identifier) windows in System Settings → Privacy & Security.")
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

        if isBrowser {
            info.website = getBrowserUrl(app: app, document: info.document, attribute: attribute)
        }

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

    private func getBrowserUrl(
        app: AXUIElement,
        document: String?,
        attribute: (AXUIElement, String) -> CFTypeRef?
    ) -> URL? {
        if let document {
            return webURL(document)
        }

        // Some browsers expose the page URL only on the focused web area.
        // Walk up from focus to avoid reading links or inactive tabs.
        var element = attribute(app, kAXFocusedUIElementAttribute)
        for _ in 0..<32 {
            guard let current = element, CFGetTypeID(current) == AXUIElementGetTypeID() else { break }
            let node = current as! AXUIElement
            if attribute(node, kAXRoleAttribute) as? String == "AXWebArea" {
                let value = attribute(node, kAXURLAttribute)
                return webURL((value as? URL)?.absoluteString ?? (value as? String))
            }
            element = attribute(node, kAXParentAttribute)
        }
        return nil
    }

    private func webURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
    
    
}
