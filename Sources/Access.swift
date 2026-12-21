// Access.swift
// The two macOS permissions Guardian needs: Accessibility and Input Monitoring.

import AppKit
import ApplicationServices
import CoreGraphics

enum Access {

    /// Accessibility: lets the app create the event tap.
    static var accessibility: Bool {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Input Monitoring: lets the tap see keyboard events. Checking never shows a prompt.
    static var inputMonitoring: Bool { CGPreflightListenEventAccess() }

    /// Both are needed before Guardian can lock.
    static var allGranted: Bool { accessibility && inputMonitoring }

    /// Shows the system Accessibility prompt. This is also what adds Guardian to the Accessibility
    /// list, so the user only has to flip its switch instead of adding the app by hand.
    static func promptAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Same for Input Monitoring: shows the system prompt, which also adds Guardian to that list.
    static func promptInputMonitoring() { _ = CGRequestListenEventAccess() }

    static func openAccessibilityPane() { open("Privacy_Accessibility") }

    static func openInputMonitoringPane() { open("Privacy_ListenEvent") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
