// AppController.swift
// The app delegate: wires the lock, the global shortcut, the menu and the settings window together.

import AppKit
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "AppController")

@MainActor
final class AppController: NSObject, NSApplicationDelegate {

    let lock = LockController()
    private let hotKey = GlobalHotKey()
    private(set) var menu: StatusMenu!
    private var settings: SettingsWindowController?

    private let environment = ProcessInfo.processInfo.environment
    /// Screenshot helper: any GUARDIAN_PREVIEW value skips the permission alert.
    private var isPreview: Bool { environment["GUARDIAN_PREVIEW"] != nil }
    /// GUARDIAN_SELFTEST=<seconds>: lock, re-arm, release by itself, print the result and quit.
    private var selfTestSeconds: Double? { environment["GUARDIAN_SELFTEST"].flatMap(Double.init) }

    // MARK: – Launch and quit

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !isPreview && selfTestSeconds == nil { quitOtherInstances() }

        menu = StatusMenu(lock: lock, actions: self)
        lock.onChange = { [weak self] _ in self?.menu.refresh() }

        hotKey.onPress = { [weak self] in self?.toggleLock() }
        hotKey.bind(AppSettings.lockShortcut)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)

        lock.syncAccess()
        if !Access.accessibility && !isPreview { showAccessAlert(accessibility: true) }

        NSApp.setActivationPolicy(.regular)     // shows up in Force Quit
        log.info("Ready. Shortcut: \(AppSettings.lockShortcut.label)")
        if let seconds = selfTestSeconds { runSelfTest(seconds: seconds) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        lock.release()
        hotKey.release()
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

    private func showSettings(recordShortcut: Bool) {
        let controller = settings ?? SettingsWindowController()
        settings = controller
        if recordShortcut { controller.viewModel.beginRecording() }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: – Self-test

    /// Locks, re-arms halfway and releases at the end without needing Touch ID, so the lock core can
    /// be checked on a real Mac. Input is blocked for the whole duration, so keep it short.
    private func runSelfTest(seconds: Double) {
        func report(_ line: String) { print("selftest: \(line)"); fflush(stdout) }
        do { try lock.lock() } catch {
            report("FAIL could not lock: \(error.localizedDescription)")
            exit(2)
        }
        report("locked, state=\(lock.state.title), accessibility=\(Access.accessibility)")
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

    private func makeAlert(style: NSAlert.Style, text: String) -> NSAlert {
        let alert = NSAlert()
        if let path = Bundle.main.path(forResource: "AppIcon", ofType: "icns") { alert.icon = NSImage(contentsOfFile: path) }
        alert.informativeText = text
        alert.alertStyle = style
        NSApp.activate(ignoringOtherApps: true)
        return alert
    }
}
