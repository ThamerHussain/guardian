// UnlockAuthenticator.swift
// Touch ID gate for leaving a locked state.
//
// Touch ID reads the sensor through the Secure Enclave, so it still works while the
// CGEventTap swallows every HID event. The password fallback needs the keyboard, so
// while it is showing, keyboard events are let through (pointer events stay blocked).
// The fallback is only used when Touch ID is unavailable or locked out
// (5 failed attempts), so a lock can never become permanent.

import Foundation
import LocalAuthentication
import os.log

private let logger = Logger(subsystem: "local.guardian.app", category: "UnlockAuthenticator")

final class UnlockAuthenticator {
    static let shared = UnlockAuthenticator()
    private init() {}

    /// Main-thread only. The event tap runs on the main run loop and reads this.
    private(set) var isAuthenticating = false
    /// True only while the password fallback sheet is up and needs typed input.
    private(set) var allowKeyboardPassthrough = false

    /// Shows the system Touch ID sheet. `completion` runs on the main thread with true on success.
    func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        assert(Thread.isMainThread)
        guard !isAuthenticating else { return }
        isAuthenticating = true

        let context = LAContext()
        context.localizedCancelTitle = "Stay Locked"
        var probeError: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &probeError) {
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { [weak self] ok, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if ok {
                        self.finish(true, completion)
                    } else if let laError = error as? LAError, laError.code == .biometryLockout {
                        logger.notice("Touch ID locked out — falling back to password")
                        self.passwordFallback(reason: reason, completion: completion)
                    } else {
                        logger.info("Unlock not completed: \(String(describing: error))")
                        self.finish(false, completion)
                    }
                }
            }
        } else {
            logger.notice("Touch ID unavailable (\(String(describing: probeError))) — using password")
            passwordFallback(reason: reason, completion: completion)
        }
    }

    private func passwordFallback(reason: String, completion: @escaping (Bool) -> Void) {
        allowKeyboardPassthrough = true
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] ok, error in
            DispatchQueue.main.async {
                if !ok { logger.info("Password unlock not completed: \(String(describing: error))") }
                self?.finish(ok, completion)
            }
        }
    }

    private func finish(_ ok: Bool, _ completion: (Bool) -> Void) {
        allowKeyboardPassthrough = false
        isAuthenticating = false
        completion(ok)
    }
}
