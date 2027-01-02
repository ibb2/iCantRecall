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
    let window: AXUIElement?
    let windowTitle: String
    let windowPosition: CGPoint?
    let windowSize: CGSize?
    let websiteUrl: String?
    let websiteDomain: String?
    let documentPath: String?
    let displayId: Int

    func matches(_ other: Application) -> Bool {
        pid == other.pid && bundleIdentifier == other.bundleIdentifier &&
        displayId == other.displayId && window == other.window &&
        windowTitle == other.windowTitle && websiteUrl == other.websiteUrl &&
        documentPath == other.documentPath
    }
}

class ApplicationMonitor {
    private let queue = DispatchQueue(label: "iCantRecall.windowInspection", qos: .utility)
    private var requestedAccess: Set<String> = []

    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "company.thebrowser.dia",
        "org.mozilla.firefox", "app.zen-browser.zen", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"
    ]

    func active(on displayID: Int, excluding excludedIDs: Set<String>) async -> Application? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let identifier = app.bundleIdentifier,
              identifier != Bundle.main.bundleIdentifier,
              !excludedIDs.contains(identifier) else {
            return nil
        }
        let pid = app.processIdentifier
        let isBrowser = Self.browsers.contains(identifier)
        let prompt = (isBrowser || identifier == "com.apple.dt.Xcode") && requestedAccess.insert(identifier).inserted
        let window: WindowInfo? = await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: Self.windowInfo(
                    pid: pid, identifier: identifier, isBrowser: isBrowser, prompt: prompt
                ))
            }
        }
        guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            return nil
        }
        return Application(
            application: app.localizedName ?? "Unknown",
            bundleIdentifier: app.bundleIdentifier ?? "",
            pid: app.processIdentifier,
            window: window?.element,
            windowTitle: window?.title ?? "",
            windowPosition: window?.position,
            windowSize: window?.size,
            websiteUrl: window?.website?.absoluteString,
            websiteDomain: window?.website?.host,
            documentPath: Self.documentPath(window?.document),
            displayId: displayID
        )
    }

    nonisolated static func documentPath(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        if value.hasPrefix("/") {
            return URL(filePath: value).standardizedFileURL.path(percentEncoded: false)
        }
        guard let url = URL(string: value), url.isFileURL,
              url.host == nil || url.host == "" || url.host?.lowercased() == "localhost",
              url.path.hasPrefix("/") else { return nil }
        return url.standardizedFileURL.path(percentEncoded: false)
    }

    // The worker finishes all AX reads before handing off the window for identity comparison only.
    nonisolated private struct WindowInfo: @unchecked Sendable {
        let element: AXUIElement
        let title: String?
        var position: CGPoint?
        var size: CGSize?
        let document: String?
        var website: URL?
    }

    nonisolated private static func windowInfo(
        pid: pid_t, identifier: String, isBrowser: Bool, prompt: Bool
    ) -> WindowInfo? {
        var options: [String: Any] = [:]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = identifier
        }
        options[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] = prompt
        guard AXIsProcessTrustedWithOptions(options as CFDictionary) else { return nil }

        // Limit the entire parent traversal as well as each individual cross-process message.
        let deadline = ContinuousClock.now + .milliseconds(400)
        var unavailable = false
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            guard !unavailable, ContinuousClock.now < deadline,
                  AXUIElementSetMessagingTimeout(element, 0.1) == .success else { return nil }
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
            if error == .cannotComplete { unavailable = true }
            return error == .success ? value : nil
        }

        let app = AXUIElementCreateApplication(pid)
        guard let focused = attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let window = focused as! AXUIElement
        var info = WindowInfo(
            element: window,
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

    nonisolated private static func getBrowserUrl(
        app: AXUIElement,
        document: String?,
        attribute: (AXUIElement, String) -> CFTypeRef?
    ) -> URL? {
        if let url = webURL(document) {
            return url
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

    nonisolated private static func webURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}
