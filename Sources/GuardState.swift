// GuardState.swift
// What Guardian is doing right now.

import Foundation

enum GuardState: Equatable {
    /// Input is live and Guardian has everything it needs to lock.
    case ready
    /// Between ready and locked (the tap is being installed or removed).
    case switching
    /// Keyboard and trackpad are blocked until Touch ID succeeds.
    case locked
    /// Accessibility or Input Monitoring is missing.
    case needsAccess
    case failed(String)

    var isLocked: Bool { self == .locked }

    var title: String {
        switch self {
        case .ready:            return "Unlocked"
        case .switching:        return "Switching…"
        case .locked:           return "Locked"
        case .needsAccess:      return "Setup needed"
        case .failed(let why):  return "Error: \(why)"
        }
    }
}
