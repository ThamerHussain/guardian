// SettingsModel.swift
// The state behind the settings window.

import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {

    // MARK: – Permissions and lock state

    @Published var axGranted = Access.accessibility
    @Published var imGranted = Access.inputMonitoring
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

    // MARK: – Audit recording

    /// While a preview forces values on screen, nothing is saved and nothing is asked of macOS.
    private var previewing = false

    @Published var auditEnabled = AppSettings.auditEnabled {
        didSet {
            guard !previewing, auditEnabled != oldValue else { return }
            AppSettings.auditEnabled = auditEnabled
            if auditEnabled { askForCapture() }
            app?.menu.refresh()
        }
    }
    @Published var auditVideo = AppSettings.auditVideo {
        didSet { guard !previewing else { return }; AppSettings.auditVideo = auditVideo; askForCapture() }
    }
    @Published var auditVideoQuality = AppSettings.auditVideoQuality {
        didSet { guard !previewing else { return }; AppSettings.auditVideoQuality = auditVideoQuality }
    }
    @Published var auditSnapshots = AppSettings.auditSnapshots {
        didSet { guard !previewing else { return }; AppSettings.auditSnapshots = auditSnapshots }
    }
    @Published var auditSnapshotQuality = AppSettings.auditSnapshotQuality {
        didSet { guard !previewing else { return }; AppSettings.auditSnapshotQuality = auditSnapshotQuality }
    }
    @Published var auditKeep = AppSettings.auditKeep {
        didSet { guard !previewing else { return }; AppSettings.auditKeep = auditKeep }
    }
    @Published var auditCameraID = AppSettings.auditCameraID {
        didSet { guard !previewing else { return }; AppSettings.auditCameraID = auditCameraID }
    }
    @Published var auditFolder = AppSettings.auditFolder
    @Published var cameras: [CameraChoice] = []
    @Published var cameraGranted = CaptureAccess.cameraGranted

    var needsCamera: Bool { auditEnabled && (auditVideo || auditSnapshots) }
    var captureSetupRows: Int { needsCamera && !cameraGranted ? 1 : 0 }

    private var plannedFormat: CameraFormat? { Cameras.plannedFormat(cameraID: auditCameraID, quality: auditVideoQuality) }

    var auditSummary: String {
        var lines: [String] = []
        if auditVideo {
            lines.append(plannedFormat.map { "Video \($0.width)×\($0.height) @ \(Int($0.fps.rounded())) fps" } ?? "Video")
        }
        if auditSnapshots {
            let size = Cameras.photoSize(cameraID: auditCameraID, videoQuality: auditVideoQuality, photoQuality: auditSnapshotQuality)
                .map { " \($0.width)×\($0.height)" } ?? ""
            lines.append("Photos\(size) · " + (auditSnapshotQuality == .highest ? "lossless PNG" : "JPEG"))
        }
        return lines.isEmpty ? "Nothing selected" : lines.joined(separator: "\n")
    }

    var videoNote: String {
        guard let format = plannedFormat else { return "No camera found on this Mac." }
        let mb = Int(AuditPlan.videoMBPerMinute(format, quality: auditVideoQuality).rounded())
        return "\(format.label), up to about \(mb) MB per minute (less when the picture is still)."
    }

    var photoNote: String {
        let pixels = plannedFormat?.pixels ?? 2_000_000
        return "About \(String(format: "%.1f", AuditPlan.photoMB(pixels: pixels, quality: auditSnapshotQuality))) MB each, at most one every few seconds."
    }

    func loadCameras() { cameras = Cameras.choices }

    /// Asks macOS for camera access right now, while the Guardian window is in front.
    /// Never done during a lock: the prompt could not be clicked then.
    func askForCapture() {
        guard auditEnabled, !previewing else { return }
        CaptureAccess.requestCamera { [weak self] in self?.refreshCapture() }
    }

    func refreshCapture() {
        if cameraGranted != CaptureAccess.cameraGranted { cameraGranted = CaptureAccess.cameraGranted }
    }

    func grantCamera() {
        if CaptureAccess.camera == .notDetermined { askForCapture() } else { CaptureAccess.openCameraPane() }
    }

    func showRecordings() { app?.showRecordings() }

    func grantInputMonitoring() { app?.grantInputMonitoring() }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Where should Guardian save audit recordings?"
        panel.directoryURL = auditFolder
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppSettings.auditFolder = url
        auditFolder = url
    }

    // MARK: – Shortcut

    @Published var shortcutLabel = AppSettings.lockShortcut.label
    @Published private(set) var isRecording = false
    @Published private(set) var stagedShortcut: Shortcut?
    @Published var shortcutMessage: String?
    @Published var shortcutMessageIsError = false

    var stagedLabel: String? { stagedShortcut?.label }

    // MARK: – Start minimized

    @Published var startMinimized = AppSettings.startMinimized {
        didSet {
            guard !previewing, startMinimized != oldValue else { return }
            AppSettings.startMinimized = startMinimized
        }
    }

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
        let im = Access.inputMonitoring
        if imGranted != im { imGranted = im }
        refreshCapture()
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
        auditFolder = AppSettings.auditFolder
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

    /// GUARDIAN_PREVIEW=locked|ready|picker|record|setup|im shows that look without locking or needing permissions.
    private func applyPreview() {
        guard let preview = ProcessInfo.processInfo.environment["GUARDIAN_PREVIEW"] else { return }
        if preview == "setup" {
            axGranted = false
            imGranted = false
        } else if preview == "audit" {
            axGranted = true
            imGranted = true
            previewing = true
            auditEnabled = true
            cameraGranted = true
        } else if preview == "im" {
            axGranted = true
            imGranted = false
        } else if ["locked", "ready", "picker", "record"].contains(preview) {
            axGranted = true
            imGranted = true
            if preview == "locked" { isLocked = true }
        }
    }
}
