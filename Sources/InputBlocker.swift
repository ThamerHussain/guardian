// InputBlocker.swift
// Swallows keyboard and trackpad input system-wide with an active CGEventTap.
//
// Why an event tap: seizing the HID devices needs root, and stopping the multitouch stream
// only affects the calling process. A tap at the HID layer sees every event before any app
// does and can drop it. It needs the Accessibility and Input Monitoring permissions.
//
// Touch ID is unaffected: the fingerprint sensor talks to the Secure Enclave, not to HID.

import ApplicationServices
import CoreGraphics
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "InputBlocker")

enum BlockerError: Error {
    /// macOS refused to create the tap (a permission is missing).
    case tapUnavailable
}

final class InputBlocker {

    /// How the blocker consults its owner while it is running.
    struct Policy {
        /// True while the password sheet needs typed keys.
        var letKeysThrough: () -> Bool
        /// A key was pressed or the trackpad was clicked: ask for Touch ID.
        var attempted: () -> Void
    }

    private(set) var isRunning = false
    /// How many events have been dropped since start (the self-test reads this).
    private(set) var droppedCount = 0
    private let policy: Policy
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var frozenAt = CGPoint.zero

    init(policy: Policy) { self.policy = policy }

    deinit { stop() }

    // MARK: – Start / stop

    func start() throws {
        guard !isRunning else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: Self.mask,
                                           callback: blockerCallback,
                                           userInfo: context) else {
            throw BlockerError.tapUnavailable
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.port = port
        self.source = source

        // Freeze the pointer so it can't drift while everything else is dropped.
        frozenAt = CGEvent(source: nil)?.location ?? .zero
        CGAssociateMouseAndMouseCursorPosition(0)
        CGWarpMouseCursorPosition(frozenAt)
        isRunning = true
        log.info("Input blocked")
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        source = nil
        port = nil
        CGAssociateMouseAndMouseCursorPosition(1)
        if isRunning { log.info("Input released") }
        isRunning = false
    }

    // MARK: – Event filter

    /// Event types the tap listens for: mouse buttons and movement, keys, system keys,
    /// scrolling, tablet and gesture events.
    private static let mask: CGEventMask = {
        let types: [Int] = Array(1...7) + [10, 11, 12, 14] + Array(18...20) + Array(22...27) + Array(29...34)
        return types.reduce(0) { $0 | (CGEventMask(1) << CGEventMask($1)) }
    }()

    private static let systemDefinedKey: UInt32 = 14

    /// True to let the event through, false to drop it.
    fileprivate func allows(_ type: CGEventType) -> Bool {
        let pass = decide(type)
        if !pass { droppedCount += 1 }
        return pass
    }

    private func decide(_ type: CGEventType) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS switches a slow tap off; turn it back on so the lock holds.
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        case .keyDown, .keyUp, .flagsChanged:
            return keyEvent(isPress: type == .keyDown)
        default:
            if type.rawValue == Self.systemDefinedKey { return keyEvent(isPress: false) }
            if type == .leftMouseDown { askForUnlock() }
            CGWarpMouseCursorPosition(frozenAt)
            return false
        }
    }

    private func keyEvent(isPress: Bool) -> Bool {
        if policy.letKeysThrough() { return true }
        if isPress { askForUnlock() }
        return false
    }

    private func askForUnlock() {
        DispatchQueue.main.async { [policy] in policy.attempted() }
    }
}

/// The C callback can't capture anything, so the blocker travels in `userInfo`.
private func blockerCallback(_ proxy: CGEventTapProxy,
                             _ type: CGEventType,
                             _ event: CGEvent,
                             _ userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let blocker = Unmanaged<InputBlocker>.fromOpaque(userInfo).takeUnretainedValue()
    return blocker.allows(type) ? Unmanaged.passUnretained(event) : nil
}
