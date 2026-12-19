// Access.swift
// The macOS permission Guardian needs (Accessibility), plus Input Monitoring as a fallback.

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

    /// Shows the system Accessibility prompt. This is also what adds Guardian to the Accessibility
    /// list, so the user only has to flip its switch instead of adding the app by hand.
    static func promptAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Same for Input Monitoring. Only needed if macOS refuses the tap even with Accessibility on.
    static func promptInputMonitoring() { _ = CGRequestListenEventAccess() }

    static func openAccessibilityPane() { open("Privacy_Accessibility") }

    static func openInputMonitoringPane() { open("Privacy_ListenEvent") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
