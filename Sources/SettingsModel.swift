// SettingsModel.swift
// The state behind the settings window.

import AppKit
import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {

    // MARK: – Permissions and lock state

    @Published var axGranted = Access.accessibility
    @Published var isLocked = false

    // MARK: – Accent colour (saved as you change it)

    @Published var accentHue = AppSettings.accentHue {
        didSet { AppSettings.accentHue = accentHue }
    }
    @Published var accentSaturation = AppSettings.accentSaturation {
        didSet { AppSettings.accentSaturation = accentSaturation }
    }
    @Published var accentBrightness = AppSettings.accentBrightness {
        didSet { AppSettings.accentBrightness = accentBrightness }
    }

    // MARK: – Shortcut

    @Published var shortcutLabel = AppSettings.lockShortcut.label
    @Published private(set) var isRecording = false
    @Published private(set) var stagedShortcut: Shortcut?
    @Published var shortcutMessage: String?
    @Published var shortcutMessageIsError = false

    var stagedLabel: String? { stagedShortcut?.label }

    // MARK: – Launch on startup

    @Published var loginNeedsApproval = false
    @Published var launchAtLogin = LoginItem.isOn {
        didSet {
            guard !syncingLogin, launchAtLogin != oldValue else { return }
            LoginItem.set(launchAtLogin)
            syncLogin()
            app?.menu.refresh()
        }
    }
    private var syncingLogin = false

    private var timer: Timer?
    private var app: AppController? { NSApp.delegate as? AppController }

    // MARK: – Lock

    func toggleLock() {
        app?.toggleLock()
        refreshLive()
    }

    // MARK: – Refreshing

    /// Cheap enough to run every second while the window is open.
    func refreshLive() {
        let ax = Access.accessibility
        if axGranted != ax { axGranted = ax }
        if let lock = app?.lock {
            lock.syncAccess()
            if isLocked != lock.state.isLocked { isLocked = lock.state.isLocked }
        }
        syncLogin()
        applyPreview()
    }

    func refresh() {
        shortcutLabel = AppSettings.lockShortcut.label
        launchAtLogin = LoginItem.isOn
        refreshLive()
    }

    func startMonitoring() {
        stopMonitoring()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshLive() }
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    /// Reads the real system state back into the switch, so it never shows something untrue.
    private func syncLogin() {
        let needsApproval = LoginItem.needsApproval
        if loginNeedsApproval != needsApproval { loginNeedsApproval = needsApproval }
        let actual = LoginItem.isOn
        if launchAtLogin != actual {
            syncingLogin = true
            launchAtLogin = actual
            syncingLogin = false
        }
    }

    func openLoginItems() { LoginItem.openSettings() }

    // MARK: – Recording a shortcut

    func beginRecording() {
        isRecording = true
        stagedShortcut = nil
        shortcutMessage = nil
    }

    func record(_ shortcut: Shortcut) { stagedShortcut = shortcut }

    func cancelRecording() {
        isRecording = false
        stagedShortcut = nil
        shortcutMessage = nil
    }

    /// Saves the staged shortcut and binds it. If macOS refuses, the old one stays.
    func saveShortcut() {
        guard let new = stagedShortcut else { return }
        let old = AppSettings.lockShortcut
        AppSettings.lockShortcut = new
        let result = app?.rebindShortcut() ?? .bound
        if result.isBound {
            shortcutMessage = "✓ Shortcut is now \(new.label)"
            shortcutMessageIsError = false
        } else {
            AppSettings.lockShortcut = old
            app?.rebindShortcut()
            shortcutMessage = "⚠️ \(result.message) Kept \(old.label)."
            shortcutMessageIsError = true
        }
        shortcutLabel = AppSettings.lockShortcut.label
        isRecording = false
        stagedShortcut = nil
    }

    // MARK: – Screenshot helper

    /// GUARDIAN_PREVIEW=locked|ready|picker|record|setup shows that look without locking or needing permissions.
    private func applyPreview() {
        guard let preview = ProcessInfo.processInfo.environment["GUARDIAN_PREVIEW"] else { return }
        if preview == "setup" {
            axGranted = false
        } else if ["locked", "ready", "picker", "record"].contains(preview) {
            axGranted = true
            if preview == "locked" { isLocked = true }
        }
    }
}
