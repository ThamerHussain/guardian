// AppController.swift
// The app delegate: wires the lock, the global shortcut, the menu and the settings window together.

import AppKit
import AVFoundation
import ImageIO
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "AppController")

@MainActor
final class AppController: NSObject, NSApplicationDelegate {

    let lock = LockController()
    private let hotKey = GlobalHotKey()
    private(set) var menu: StatusMenu!
    private var settings: SettingsWindowController?
    /// Re-checks the permissions while any are missing, so the menu-bar icon
    /// flips to the padlock as soon as the last one is granted, with no window open.
    private var accessWatcher: Timer?

    private let environment = ProcessInfo.processInfo.environment
    /// Screenshot helper: any GUARDIAN_PREVIEW value skips the permission alert.
    private var isPreview: Bool { environment["GUARDIAN_PREVIEW"] != nil }
    /// GUARDIAN_SELFTEST=<seconds>: lock, re-arm, release by itself, print the result and quit.
    private var selfTestSeconds: Double? { environment["GUARDIAN_SELFTEST"].flatMap(Double.init) }

    /// GUARDIAN_AUDIT_TEST=<seconds>: record that long (no input lock) into GUARDIAN_AUDIT_FOLDER, then print what was written.
    private var auditTestSeconds: Double? { environment["GUARDIAN_AUDIT_TEST"].flatMap(Double.init) }

    // MARK: – Launch and quit

    /// The standard Guardian and Window menus. Without them, ⌘W, ⌘M and ⌘Q do nothing in the window.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Guardian")
        appMenu.addItem(NSMenuItem(title: "Hide Guardian", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Guardian", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        if !isPreview && selfTestSeconds == nil && auditTestSeconds == nil { quitOtherInstances() }

        menu = StatusMenu(lock: lock, actions: self)
        lock.onChange = { [weak self] _ in
            self?.menu.refresh()
            self?.watchAccessIfNeeded()
        }

        hotKey.onPress = { [weak self] in self?.toggleLock() }
        hotKey.bind(AppSettings.lockShortcut)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive), name: NSApplication.didBecomeActiveNotification, object: nil)

        lock.syncAccess()
        watchAccessIfNeeded()

        NSApp.setActivationPolicy(.regular)     // shows up in Force Quit
        let quietRun = selfTestSeconds != nil || auditTestSeconds != nil
        if isPreview || (!quietRun && !AppSettings.startMinimized) { openSettings() }

        if !isPreview && auditTestSeconds == nil {
            if !Access.accessibility { showAccessAlert(accessibility: true) }
            else if !Access.inputMonitoring { showAccessAlert(accessibility: false) }
        }

        log.info("Ready. Shortcut: \(AppSettings.lockShortcut.label)")
        if environment["GUARDIAN_PREVIEW"] == "alert" { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.showAccessAlert(accessibility: false) } }
        if let seconds = selfTestSeconds { runSelfTest(seconds: seconds) }
        if let seconds = auditTestSeconds { runAuditTest(seconds: seconds) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        lock.release()
        hotKey.release()
        AuditRecorder.shared.end(wait: true)
        KeepAwake.shared.end(wait: true)
    }

    // MARK: – Menu and shortcut actions

    @objc func toggleLock() {
        do {
            try lock.toggle()
        } catch LockError.accessibilityMissing {
            showAccessAlert(accessibility: true)
        } catch LockError.inputMonitoringMissing {
            showAccessAlert(accessibility: false)
        } catch {
            showError(error.localizedDescription)
        }
    }

    @objc func openSettings() { showSettings(recordShortcut: false) }

    @objc func changeShortcut() { showSettings(recordShortcut: true) }

    @objc func toggleLaunchAtLogin() {
        LoginItem.set(!LoginItem.isOn)
        menu.refresh()
    }

    @objc func grantAccessibility() {
        Access.promptAccessibility()
        Access.openAccessibilityPane()
    }

    @objc func grantInputMonitoring() {
        Access.promptInputMonitoring()
        Access.openInputMonitoringPane()
    }

    /// Re-registers the shortcut after it was changed.
    @discardableResult
    func rebindShortcut() -> GlobalHotKey.Result {
        let result = hotKey.bind(AppSettings.lockShortcut)
        menu.refresh()
        return result
    }

    // MARK: – Windows

    /// Opens the folder with the latest (or all) audit recordings.
    @objc func showRecordings() {
        let root = AppSettings.auditFolder
        let target = AuditRecorder.shared.lastFolder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(target)
    }

    private func showSettings(recordShortcut: Bool) {
        let controller = settings ?? SettingsWindowController()
        settings = controller
        if recordShortcut { controller.viewModel.beginRecording() }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: – Self-test

    // MARK: – Audit recording test

    private func runAuditTest(seconds: Double) {
        func say(_ text: String) { print("audittest: \(text)"); fflush(stdout) }
        let folder = environment["GUARDIAN_AUDIT_FOLDER"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("guardian-audit-test", isDirectory: true)
        var cfg = AuditConfig.current()
        cfg.enabled = true
        cfg.folder = folder
        if let q = environment["GUARDIAN_AUDIT_VIDEO"].flatMap(VideoQuality.init(rawValue:)) { cfg.videoQuality = q }
        if let q = environment["GUARDIAN_AUDIT_PHOTO"].flatMap(SnapshotQuality.init(rawValue:)) { cfg.snapshotQuality = q }
        say("video=\(cfg.videoQuality.rawValue) photo=\(cfg.snapshotQuality.rawValue) camera=\(CaptureAccess.camera.rawValue)")

        showSettings(recordShortcut: false)     // a frontmost window, so macOS shows its prompt at once
        CaptureAccess.requestCamera {
            say("camera allowed=\(CaptureAccess.cameraGranted)")
            guard CaptureAccess.cameraGranted else { say("stopped: camera not allowed"); exit(2) }
            AuditRecorder.shared.begin(using: cfg)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { AuditRecorder.shared.snapshot() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { AuditRecorder.shared.snapshot() }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                AuditRecorder.shared.end(wait: true)
                self.describeAuditFiles(in: folder, say: say)
                exit(0)
            }
        }
    }

    /// Prints file facts only (sizes, formats). It never opens or shows the picture itself.
    private func describeAuditFiles(in root: URL, say: (String) -> Void) {
        let fm = FileManager.default
        guard let newest = (try? fm.contentsOfDirectory(atPath: root.path))?.filter({ $0.hasPrefix(AuditPlan.folderPrefix) }).sorted().last else {
            return say("no recording folder was created")
        }
        let dir = root.appendingPathComponent(newest, isDirectory: true)
        for name in ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() {
            let url = dir.appendingPathComponent(name)
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if name.hasSuffix(".mov") {
                let asset = AVURLAsset(url: url)
                let seconds = CMTimeGetSeconds(asset.duration)
                say("\(name): \(bytes) bytes, \(String(format: "%.1f", seconds)) s, \(String(format: "%.2f", seconds > 0 ? Double(bytes) / seconds * 60 / 1_000_000 : 0)) MB per minute")
                for track in asset.tracks {
                    guard let desc = (track.formatDescriptions.first as! CMFormatDescription?) else { continue }
                    let code = CMFormatDescriptionGetMediaSubType(desc)
                    let fourcc = String((0..<4).map { Character(UnicodeScalar(UInt8((code >> UInt32(24 - 8 * $0)) & 0xff))) })
                    if track.mediaType == .video {
                        say("  video \(fourcc) \(Int(track.naturalSize.width))x\(Int(track.naturalSize.height)) @ \(String(format: "%.1f", track.nominalFrameRate)) fps, \(Int(track.estimatedDataRate / 1000)) kbps")
                    }
                }
            } else if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                say("\(name): \(bytes) bytes, \(props[kCGImagePropertyPixelWidth] ?? "?")x\(props[kCGImagePropertyPixelHeight] ?? "?")")
            } else {
                say("\(name): \(bytes) bytes")
            }
        }
    }

    /// Locks, re-arms halfway and releases at the end without needing Touch ID, so the lock core can
    /// be checked on a real Mac. Input is blocked for the whole duration, so keep it short.
    private func runSelfTest(seconds: Double) {
        func report(_ line: String) { print("selftest: \(line)"); fflush(stdout) }
        do { try lock.lock() } catch {
            report("FAIL could not lock: \(error.localizedDescription)")
            exit(2)
        }
        report("locked, state=\(lock.state.title), accessibility=\(Access.accessibility), inputMonitoring=\(Access.inputMonitoring)")
        // Inject an F13 press at the HID layer; a working lock must swallow it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            let before = self.lock.droppedEvents
            for down in [true, false] {
                CGEvent(keyboardEventSource: nil, virtualKey: 0x69, keyDown: down)?.post(tap: .cghidEventTap)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                report("injected F13 press, dropped \(self.lock.droppedEvents - before) event(s)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds / 2) { [self] in
            lock.rearm()
            report("re-armed, state=\(lock.state.title)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
            lock.release()
            report("released, state=\(lock.state.title)")
            exit(lock.state == .ready ? 0 : 3)
        }
    }

    // MARK: – System events

    @objc private func systemDidWake() { lock.rearm() }

    /// Coming back from System Settings: check right away instead of waiting for the next tick.
    @objc private func appDidBecomeActive() { lock.syncAccess() }

    /// Polls once a second while a permission is missing, and stops once all are granted.
    private func watchAccessIfNeeded() {
        guard lock.state == .needsAccess else {
            accessWatcher?.invalidate()
            accessWatcher = nil
            return
        }
        guard accessWatcher == nil else { return }
        accessWatcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.lock.syncAccess()
        }
    }

    /// Only one Guardian may run, or two taps would fight over the same input.
    private func quitOtherInstances() {
        let me = ProcessInfo.processInfo.processIdentifier
        let id = Bundle.main.bundleIdentifier ?? "local.guardian.app"
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: id) where other.processIdentifier != me {
            other.terminate()
        }
    }

    // MARK: – Alerts

    private func showAccessAlert(accessibility: Bool) {
        let name = accessibility ? "Accessibility" : "Input Monitoring"
        let alert = makeAlert(style: .warning, text: """
            Guardian needs \(name) access to block the keyboard and trackpad.

            Turn Guardian on in System Settings → Privacy & Security → \(name). \
            If it is already on, remove it with the minus button and add it again.
            """)
        alert.addButton(withTitle: "Open \(name) Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            accessibility ? grantAccessibility() : grantInputMonitoring()
        }
    }

    private func showError(_ message: String) {
        makeAlert(style: .critical, text: message).runModal()
    }

    /// The app icon as a concrete bitmap. Loading the .icns lazily inside an alert once showed a blank
    /// document on a fresh install, so the PNG (or .icns) is decoded and rasterised up front.
    private static let alertIcon: NSImage? = {
        let urls = [Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
                    Bundle.main.url(forResource: "AppIcon", withExtension: "icns")].compactMap { $0 }
        let side = 256
        for url in urls {
            guard let source = NSImage(contentsOf: url), source.isValid,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            source.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
            NSGraphicsContext.restoreGraphicsState()
            let icon = NSImage(size: NSSize(width: 128, height: 128))
            icon.addRepresentation(rep)
            return icon
        }
        return NSApp.applicationIconImage
    }()

    private func makeAlert(style: NSAlert.Style, text: String) -> NSAlert {
        let alert = NSAlert()
        alert.icon = Self.alertIcon
        alert.informativeText = text
        alert.alertStyle = style
        NSApp.activate(ignoringOtherApps: true)
        return alert
    }
}
