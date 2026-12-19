// KeepAwake.swift
// Keeps the Mac (and display) awake while input is locked.
//
// Primary: drives Amphetamine via AppleScript (start/end an indefinite session).
// Fallback: a native IOPMAssertion if Amphetamine is missing or automation is denied.
// All work runs on one serial queue so begin/end can never be reordered, and nothing
// blocks the main thread (the event tap runs there and must stay responsive).

import Foundation
import IOKit.pwr_mgt
import os.log

private let logger = Logger(subsystem: "local.guardian.app", category: "KeepAwake")

final class KeepAwake {
    static let shared = KeepAwake()
    private init() {}

    private let queue = DispatchQueue(label: "keepawake")
    private var weStartedAmphetamineSession = false
    private var usedAmphetamine = false
    private var assertionID: IOPMAssertionID = 0
    private var active = false

    /// Output is "started" (we own the session) or "reused" (user already had one running).
    private static let startScript = """
    tell application "Amphetamine"
        if session is active then
            prevent display sleep
            prevent screen saver
            return "reused"
        else
            start new session with options {duration:0, interval:0, displaySleepAllowed:false}
            prevent screen saver
            return "started"
        end if
    end tell
    """
    private static let endScript = "tell application \"Amphetamine\" to end session"

    func begin() {
        queue.async { [self] in
            guard !active else { return }
            active = true
            let (status, out) = Self.osascript(Self.startScript)
            if status == 0, out == "started" || out == "reused" {
                usedAmphetamine = true
                weStartedAmphetamineSession = (out == "started")
                logger.info("Amphetamine keep-awake: \(out)")
            } else {
                logger.notice("Amphetamine unavailable (\(status): \(out)) — using IOPMAssertion")
                usedAmphetamine = false
                IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Guardian: input locked" as CFString,
                    &assertionID
                )
            }
        }
    }

    /// Ends whatever `begin()` started. `wait` blocks until done (use only at app exit).
    func end(wait: Bool = false) {
        let work = { [self] in
            guard active else { return }
            active = false
            if usedAmphetamine, weStartedAmphetamineSession {
                _ = Self.osascript(Self.endScript)
            }
            if assertionID != 0 {
                IOPMAssertionRelease(assertionID)
                assertionID = 0
            }
            usedAmphetamine = false
            weStartedAmphetamineSession = false
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    private static func osascript(_ source: String) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (p.terminationStatus, text)
    }
}
