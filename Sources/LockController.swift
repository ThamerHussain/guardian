// LockController.swift
// Owns the lock: when to block input, when to ask for Touch ID, and what stays awake meanwhile.

import Foundation
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "LockController")

enum LockError: LocalizedError {
    case accessibilityMissing
    case inputMonitoringMissing

    var errorDescription: String? {
        switch self {
        case .accessibilityMissing:
            return "Accessibility access is needed. Turn Guardian on in System Settings → Privacy & Security → Accessibility."
        case .inputMonitoringMissing:
            return "Input Monitoring access is needed. Turn Guardian on in System Settings → Privacy & Security → Input Monitoring."
        }
    }
}

final class LockController {

    private(set) var state: GuardState = .ready {
        didSet {
            guard state != oldValue else { return }
            if state.isLocked {
                KeepAwake.shared.begin()
                AuditRecorder.shared.begin()
            } else if oldValue.isLocked {
                KeepAwake.shared.end()
                AuditRecorder.shared.end()
            }
            onChange?(state)
        }
    }

    /// Events dropped since the lock started.
    var droppedEvents: Int { blocker.droppedCount }

    /// Called on the main thread whenever the state changes.
    var onChange: ((GuardState) -> Void)?

    private lazy var blocker = InputBlocker(policy: .init(
        letKeysThrough: { UnlockAuthenticator.shared.allowKeyboardPassthrough },
        attempted: { [unowned self] in self.requestUnlock() }
    ))

    // MARK: – Actions

    /// Locks when unlocked, asks for Touch ID when locked.
    func toggle() throws {
        switch state {
        case .locked:     requestUnlock()
        case .switching:  break
        default:          try lock()
        }
    }

    /// Set when the tap failed although Accessibility is on. Then macOS wants Input Monitoring too.
    private(set) var inputMonitoringNeeded = false

    func lock() throws {
        state = .switching
        do {
            try blocker.start()
        } catch {
            state = .needsAccess
            // Accessibility is the usual cause. If it is on and the tap still fails, Input Monitoring is the other one.
            inputMonitoringNeeded = Access.accessibility
            throw Access.accessibility ? LockError.inputMonitoringMissing : LockError.accessibilityMissing
        }
        inputMonitoringNeeded = false
        state = .locked
    }

    /// Shows the Touch ID sheet and unlocks if it succeeds. One sheet at a time.
    func requestUnlock() {
        guard state.isLocked else { return }
        AuditRecorder.shared.snapshot()
        UnlockAuthenticator.shared.authenticate(reason: "Unlock Guardian") { [weak self] success in
            guard success, let self, self.state.isLocked else { return }
            self.release()
        }
    }

    /// Lifts the lock without asking. Only for quitting the app.
    func release() {
        blocker.stop()
        state = .ready
    }

    /// macOS can switch the tap off during sleep, so put it back after waking.
    func rearm() {
        guard state.isLocked else { return }
        log.info("Re-arming after wake")
        AuditRecorder.shared.resumeAfterWake()
        blocker.stop()
        do { try blocker.start() } catch {
            log.error("Could not re-arm: \(error.localizedDescription)")
            state = .needsAccess
        }
    }

    /// Keeps ready / needs-access in step with the real permissions. Leaves a lock alone.
    func syncAccess() {
        guard !state.isLocked, state != .switching else { return }
        state = Access.accessibility ? .ready : .needsAccess
    }
}
