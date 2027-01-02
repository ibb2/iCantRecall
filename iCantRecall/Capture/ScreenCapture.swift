//
//  ScreenCapture.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import Observation
import AppKit
import ImageIO
import ScreenCaptureKit

@MainActor
@Observable
final class ScreenCapture: NSObject {
    private static let pauseKey = "capturePausedUntil"
    private(set) var pausedUntil: Date? {
        didSet { UserDefaults.standard.set(pausedUntil, forKey: Self.pauseKey) }
    }
    private var enabled = false
    private var locked = false
    private var sleeping = false
    private var sessionInactive = false
    private var generation = 0
    private var activation = 0
    @ObservationIgnored private var switchTask: Task<Void, Never>?
    @ObservationIgnored private var capturing = false
    @ObservationIgnored private var pendingSwitch = false
    private static let exclusionsKey = "excludedApplicationIDs"
    var excludedApplicationIDs: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: ScreenCapture.exclusionsKey) ?? []
    ) {
        didSet {
            guard excludedApplicationIDs != oldValue else { return }
            UserDefaults.standard.set(excludedApplicationIDs.sorted(), forKey: Self.exclusionsKey)
        }
    }

    private(set) var captureError: String?
    var isSuspended: Bool { locked || sleeping || sessionInactive }
    var isPaused: Bool { !enabled || pausedUntil != nil || isSuspended }
    @ObservationIgnored private var timer: Task<Void, Never>?
    private(set) var lastCapture: Date?
    private let ocr = OCRService()
    private let monitor = ApplicationMonitor()
    private(set) var lastCaptureImage: CGImage?


    init(automaticallyCapture: Bool = true) {
        super.init()
        guard automaticallyCapture else { return }
        pausedUntil = UserDefaults.standard.object(forKey: Self.pauseKey) as? Date
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(applicationActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemChanged), name: name, object: nil)
        }
        for name in [Self.screenLocked, Self.screenUnlocked] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(systemChanged), name: name, object: nil, suspensionBehavior: .deliverImmediately
            )
        }
        start(requestAccess: false)
    }

    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    @objc private func applicationActivated(_ notification: Notification) {
        activation += 1
        switchTask?.cancel()
        pendingSwitch = false
        guard !isPaused else { return }
        switchTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch { return }
            guard let self, !Task.isCancelled, !self.isPaused else { return }
            self.switchTask = nil
            if self.capturing {
                self.pendingSwitch = true
            } else {
                await self.snap(requestAccess: false)
            }
        }
    }

    @objc private func systemChanged(_ notification: Notification) {
        switch notification.name {
        case Self.screenLocked: locked = true
        case Self.screenUnlocked: locked = false
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionInactive = false
        default: return
        }
        restartCycle()
    }

    private func restartCycle() {
        generation += 1
        switchTask?.cancel()
        switchTask = nil
        pendingSwitch = false
        timer?.cancel()
        timer = nil
        if let deadline = pausedUntil {
            let remaining = deadline.timeIntervalSinceNow
            if remaining > 0 {
                timer = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(remaining), clock: .continuous)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    self?.restartCycle()
                }
                return
            }
            pausedUntil = nil
        }
        guard !isPaused else { return }
        timer = Task { [weak self] in
            let clock = ContinuousClock()
            var deadline = clock.now + .seconds(5)
            while !Task.isCancelled {
                do {
                    try await clock.sleep(until: deadline)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                if self.switchTask == nil { await self.snap(requestAccess: false) }
                // Skip missed ticks when processing takes longer than one interval.
                repeat { deadline += .seconds(5) } while deadline <= clock.now
            }
        }
    }

    deinit {
        switchTask?.cancel()
        timer?.cancel()
        DistributedNotificationCenter.default().removeObserver(self)
    }

    func pause(until deadline: Date) {
        guard enabled, !isSuspended, deadline > .now else { return }
        pausedUntil = deadline
        restartCycle()
    }

    func togglePause() {
        guard !isSuspended else { return }
        if isPaused {
            pausedUntil = nil
            start(requestAccess: true)
        } else {
            enabled = false
            restartCycle()
        }
    }

    private func start(requestAccess: Bool) {
        guard hasAccess(requestIfNeeded: requestAccess) else {
            permissionDenied()
            return
        }
        captureError = nil
        enabled = true
        restartCycle()
    }

    private func permissionDenied() {
        enabled = false
        captureError = String(localized: "Allow screen recording for iCantRecall in System Settings → Privacy & Security, then resume capture.")
        restartCycle()
    }

    private func hasAccess(requestIfNeeded: Bool) -> Bool {
        CGPreflightScreenCaptureAccess() || (requestIfNeeded && CGRequestScreenCaptureAccess())
    }

    func snap(requestAccess: Bool) async {
        guard !capturing, !isSuspended, !Task.isCancelled else { return }
        capturing = true
        defer {
            capturing = false
            if pendingSwitch {
                pendingSwitch = false
                let revision = activation
                let cycle = generation
                Task { [weak self] in
                    guard let self, !self.isPaused, self.generation == cycle,
                          self.activation == revision else { return }
                    await self.snap(requestAccess: false)
                }
            }
        }
        let cycle = generation
        guard hasAccess(requestIfNeeded: requestAccess) else {
            permissionDenied()
            return
        }

        let initialActivation = activation

        var saving = false
        do {
            let configuration = SCScreenshotConfiguration()
            configuration.fileURL = nil

            let availableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard generation == cycle, !Task.isCancelled else { return }
            guard let display = availableContent.displays.first else {
                print("no display available")
                return
            }

            let exclusions = excludedApplicationIDs
            let includedApps = availableContent.applications.filter { app in
                app.bundleIdentifier != Bundle.main.bundleIdentifier &&
                    !exclusions.contains(app.bundleIdentifier)
            }
            let filter = SCContentFilter(display: display, including: includedApps, exceptingWindows: [])

            let displayID = Int(display.displayID)
            func isCurrent() -> Bool {
                generation == cycle && activation == initialActivation &&
                exclusions == excludedApplicationIDs && !Task.isCancelled
            }
            guard isCurrent(),
                  let currentApplication = await monitor.active(on: displayID, excluding: exclusions),
                  isCurrent() else { return }
            let screenshotManager = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
            guard generation == cycle, !Task.isCancelled else { return }
            let capturedAt = Date.now
            guard isCurrent(),
                  let after = await monitor.active(on: displayID, excluding: exclusions),
                  isCurrent(),
                  currentApplication.matches(after) else { return }
            if let screenshot = screenshotManager.sdrImage {
                saving = true
                let database = try AppDatabase.shared.get()
                let hash = dHash(image: screenshot)
                if let hash, try isDuplicate(hash: hash, application: currentApplication, in: database, capturedAt: capturedAt) {
                    captureError = nil
                    lastCapture = capturedAt
                    print("Skipped duplicate screenshot")
                    return
                }

                guard let png = NSBitmapImageRep(cgImage: screenshot).representation(using: .png, properties: [:]) else {
                    print("Screenshot failed to encode as PNG")
                    return
                }


                let id = try database.saveScreenshot(png: png, hash: hash, capturedAt: capturedAt, activeApplication: currentApplication)

                lastCapture = capturedAt
                captureError = nil
                lastCaptureImage = screenshot
                Task(priority: .background) {
                    do {
                        let vector = try await ImageEmbedding.shared.encode(screenshot)
                        try await database.saveImageEmbedding(vector, for: id)
                    } catch {
                        print("Failed to embed screenshot \(id): \(error)")
                    }
                }
                do {
                    let text = try await ocr.extractText(screenshot: screenshot)
                    try await database.saveTranscript(text, for: id)
                } catch {
                    print("Failed to transcribe screenshot \(id): \(error)")
                }
            } else {
                print("Capture returned no SDR image")
            }
        } catch {
            guard generation == cycle, !Task.isCancelled else { return }
            if (error as? SCStreamError)?.code == .userDeclined {
                permissionDenied()
            } else if !saving {
                captureError = error.localizedDescription
            } else {
                captureError = String(localized: "Couldn’t save the screenshot. Check disk space and write access. \(error.localizedDescription)")
                enabled = false
                restartCycle()
            }
        }
    }
}

private func isDuplicate(hash: Int64, application: Application, in database: AppDatabase, capturedAt: Date) throws -> Bool {

    guard let previous = try database.latestScreenshot(matching: application),
          FileManager.default.fileExists(atPath: previous.url.path(percentEncoded: false)) else {
        return false
    }

    // Imported screenshots may need their hash calculated once.
    guard let previousHash = previous.hash ?? loadCGImage(from: previous.url).flatMap(dHash) else {
        return false
    }

    let duplicate = (hash ^ previousHash).nonzeroBitCount <= 2

    if duplicate || previous.hash == nil {
        try database.updateScreenshot(url: previous.url, hash: previousHash, seenAt: duplicate ? capturedAt : nil)
    }

    return duplicate
}

private func dHash(image: CGImage) -> Int64? {
    // dHash algorithm
    // https://www.hackerfactor.com/blog/index.php?/archives/529-Kind-of-Like-That.html

    guard let context = CGContext(
        data: nil, // Core Graphics automatically allocates and manages the memory
        width: 9,
        height: 8,
        bitsPerComponent: 8,
        bytesPerRow: 9, // 0 lets Core Graphics calculate the optimal row stride
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    ) else { return nil }

    context.draw(image, in: CGRect(x: 0, y:0, width: 9, height: 8))

    guard let pixelData = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var dHash: Int64 = 0

    // This for loop should get each pixel for each row and compare brightness
    for y in 0..<8 {
        for x in 0..<8 {
            let index = y * context.bytesPerRow + x

            let pixel = pixelData[index]
            let rightPixel = pixelData[index + 1]

            dHash <<= 1
            if rightPixel > pixel {
                dHash |= 1
            }
        }
    }

    return dHash
}

private func loadCGImage(from url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
        return nil
    }

    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}
