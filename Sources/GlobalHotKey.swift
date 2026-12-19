// GlobalHotKey.swift
// Registers the lock shortcut with macOS so it works from any app.

import Carbon
import Foundation
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "GlobalHotKey")

final class GlobalHotKey {

    enum Result: Equatable {
        case bound
        /// macOS or another app already owns this combination.
        case taken
        case error(OSStatus)

        var isBound: Bool { self == .bound }

        var message: String {
            switch self {
            case .bound:        return "Shortcut ready."
            case .taken:        return "That shortcut is already used by macOS or another app."
            case .error(let s): return "macOS refused the shortcut (error \(s))."
            }
        }
    }

    /// Runs on the main queue when the shortcut is pressed.
    var onPress: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4752444E   // 'GRDN'
    private static let hotKeyID: UInt32 = 1

    /// Replaces any previous binding with `shortcut`.
    @discardableResult
    func bind(_ shortcut: Shortcut) -> Result {
        release()
        installHandlerOnce()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: Self.hotKeyID)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else {
            log.warning("Could not bind \(shortcut.label): status \(status)")
            return status == OSStatus(eventHotKeyExistsErr) ? .taken : .error(status)
        }
        hotKey = ref
        log.info("Bound \(shortcut.label)")
        return .bound
    }

    func release() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    private func installHandlerOnce() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == GlobalHotKey.signature, id.id == GlobalHotKey.hotKeyID else {
                return OSStatus(eventNotHandledErr)
            }
            let owner = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { owner.onPress?() }
            return noErr
        }, 1, &spec, me, &handler)
    }

    deinit {
        release()
        if let handler { RemoveEventHandler(handler) }
    }
}
