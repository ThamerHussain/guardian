// Tests/main.swift
// Runs against the real sources (see scripts/test.sh). No test framework needed.

import Foundation

var failures = 0
var count = 0

func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    count += 1
    if !condition() {
        failures += 1
        print("FAIL  \(name)")
    }
}

// MARK: – Shortcut

check(Shortcut.standard.label == "⌃⌥⌘Z", "standard shortcut label")
check(Shortcut.standard.isUsable, "standard shortcut is usable")
check(Shortcut(keyCode: 0x06, modifiers: 0).isUsable == false, "a bare letter is not a usable shortcut")
check(Shortcut(keyCode: 0x61, modifiers: 0).isUsable, "a bare function key is usable")
check(Shortcut(keyCode: 0x61, modifiers: 0).label == "F6", "function key label")
check(Shortcut(keyCode: 0x11, modifiers: Shortcut.Modifier.command).label == "⌘T", "single modifier label")
check(Shortcut(keyCode: 0x31, modifiers: Shortcut.Modifier.option | Shortcut.Modifier.shift).label == "⌥⇧Space", "modifier order and Space")
check(Shortcut.name(forKeyCode: 0x00) == "A", "key code 0 is A")
check(Shortcut.name(forKeyCode: 0x2F) == ".", "key code 0x2F is a period")
check(Shortcut.name(forKeyCode: 0x24) == "↩", "return key")
check(Shortcut.name(forKeyCode: 0x0A) == "Key A", "unused code 10 falls back")
check(Shortcut.name(forKeyCode: 0xFF) == "Key FF", "unknown code falls back")
for (code, letter) in [(0x01, "S"), (0x07, "X"), (0x0B, "B"), (0x23, "P"), (0x2D, "N"), (0x2E, "M")] {
    check(Shortcut.name(forKeyCode: UInt32(code)) == letter, "key code \(code) is \(letter)")
}

// MARK: – State

check(GuardState.ready.isLocked == false, "ready is not locked")
check(GuardState.locked.isLocked, "locked is locked")
check(GuardState.switching.isLocked == false, "switching is not locked")
check(GuardState.needsAccess.title == "Setup needed", "needs-access title")
check(GuardState.failed("x") == GuardState.failed("x"), "failed states compare by message")
check(GuardState.failed("x") != GuardState.failed("y"), "different failures differ")

// MARK: – Settings

check(AppSettings.accent(fromLegacyTone: 0).saturation == 0, "tone 0 is white")
check(AppSettings.accent(fromLegacyTone: 0).brightness == 1, "tone 0 is bright")
check(AppSettings.accent(fromLegacyTone: 0.5).saturation == 1, "tone 0.5 is vivid")
check(AppSettings.accent(fromLegacyTone: 0.25).saturation == 0.5, "tone 0.25 is half saturated")
check(abs(AppSettings.accent(fromLegacyTone: 1).brightness - 0.16) < 0.0001, "tone 1 is dark")
check(AppSettings.accent(fromLegacyTone: 7).brightness == AppSettings.accent(fromLegacyTone: 1).brightness, "tone is clamped")

let saved = AppSettings.lockShortcut
AppSettings.lockShortcut = Shortcut(keyCode: 0x11, modifiers: Shortcut.Modifier.control)
check(AppSettings.lockShortcut == Shortcut(keyCode: 0x11, modifiers: Shortcut.Modifier.control), "shortcut survives a save")
AppSettings.lockShortcut = saved

print(failures == 0 ? "PASS  \(count) checks" : "\(failures) of \(count) checks failed")
exit(failures == 0 ? 0 : 1)
