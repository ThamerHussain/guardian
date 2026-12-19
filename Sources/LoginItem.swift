// LoginItem.swift
// "Launch on startup", through the system login-item service.

import ServiceManagement
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "LoginItem")

enum LoginItem {

    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// True when macOS wants the user to approve the item in System Settings.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Turns the item on or off. Returns false if macOS refused.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if on {
                if service.status != .enabled { try service.register() }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
            return true
        } catch {
            log.error("Login item change failed: \(error.localizedDescription)")
            return false
        }
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
