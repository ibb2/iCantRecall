//
//  ApplicationMonitor.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 31/12/2026.
//

import Foundation
import AppKit
import ScreenCaptureKit

struct Application {
    let application: String
    let bundleIdentifier: String
    let pid: String
    let icon: NSImage?
    let windowTitle: String
    let websiteUrl: String?
    let websiteDomain: String?
    let documentPath: String?
    let displayId: Int
    let capturedAt: String
    let lastSeenAt: String
}

class ApplicationMonitor {
    // TODO: Add iCantRecall exclusion and filtered apps exclusion.
    // TODO: Handle/Support multiple displays. Right now this assumes 1 display and laptop.
    
    
    private var observer: NSObjectProtocol?
    private var activeApplication: Application?
    
    func start() {
        // This detects windows changes else manually checks the active window.
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .none) { notification in
            
            guard let frontApp = notification.userInfo?[
                NSWorkspace.applicationUserInfoKey
            ] as? NSRunningApplication else {  self.active(); return }
            
            let currentWindowInfo: SCWindow? = self.windowInfo() ?? nil
            
            self.activeApplication = Application(application: frontApp.localizedName!, bundleIdentifier: frontApp.bundleIdentifier!, pid: frontApp.processIdentifier, icon:frontApp.icon, windowTitle: currentWindowInfo?.title, websiteUrl: "", websiteDomain: "", documentPath: "", displayId: 1, capturedAt: Date.now.ISO8601Format(), lastSeenAt: Date.now.ISO8601Format())
            
            print(self.activeApplication?.application ?? "Unknown")
        }
    }
    
    func active() {
        // This will get the metadata of the current active window through NSWorkspace
        
        let workspace = NSWorkspace()
        guard let runningApps = workspace.frontmostApplication else {return}
        
        let foremostApplication = Application(application: runningApps.localizedName!, bundleIdentifier: runningApps.bundleIdentifier!, pid: runningApps.processIdentifier, icon:runningApps.icon, windowTitle: "", websiteUrl: "", websiteDomain: "", documentPath: "", displayId: 1, capturedAt: Date.now.ISO8601Format(), lastSeenAt: Date.now.ISO8601Format())
        
        self.activeApplication = foremostApplication
        

    }
    
    func windowInfo() async throws -> SCWindow? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let application = activeApplication else { return nil }

        return content.windows.first { window in
            window.owningApplication?.applicationName == application.application && window.isActive
        }
    }
    
    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(observer)
        self.observer = nil
    }
    
    deinit {
        stop()
    }
}
