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

// MARK: – Audit recording

let sample = [
    CameraFormat(width: 1552, height: 1552, fps: 30), CameraFormat(width: 1760, height: 1328, fps: 30),
    CameraFormat(width: 1328, height: 1760, fps: 30), CameraFormat(width: 1920, height: 1080, fps: 30),
    CameraFormat(width: 1080, height: 1920, fps: 30), CameraFormat(width: 1280, height: 720, fps: 30),
    CameraFormat(width: 640, height: 480, fps: 30)
]
check(AuditPlan.pick(from: sample, quality: .highest) == CameraFormat(width: 1760, height: 1328, fps: 30), "highest: biggest landscape format, not the square or portrait crops")
check(AuditPlan.pick(from: sample, quality: .high) == CameraFormat(width: 1920, height: 1080, fps: 30), "high: 1080p class")
check(AuditPlan.pick(from: sample, quality: .standard) == CameraFormat(width: 1280, height: 720, fps: 30), "standard: 720p class")
check(AuditPlan.pick(from: sample, quality: .low) == CameraFormat(width: 640, height: 480, fps: 30), "low: 480p class")
check(AuditPlan.pick(from: [], quality: .highest) == nil, "no formats, no pick")
check(AuditPlan.pick(from: [CameraFormat(width: 1920, height: 1080, fps: 24), CameraFormat(width: 1920, height: 1080, fps: 60)], quality: .highest)?.fps == 60, "faster frame rate wins at equal size")
check(CameraFormat(width: 1920, height: 1080, fps: 240).fps == 60, "frame rate is capped at 60")
check(AuditPlan.pick(from: [CameraFormat(width: 4000, height: 3000, fps: 30)], quality: .low)?.width == 4000, "if nothing fits a level, the smallest available is used")
check(AuditPlan.pick(from: [CameraFormat(width: 1080, height: 1920, fps: 30)], quality: .highest)?.height == 1920, "portrait-only cameras still work")

let day = Date(timeIntervalSince1970: 1_800_000_000)
let name = AuditPlan.folderName(for: day)
check(name.hasPrefix("Guardian 20"), "folder name has the Guardian prefix")
check(AuditPlan.date(fromFolderName: name) == day, "folder name round-trips to the same moment")
check(AuditPlan.date(fromFolderName: "Holiday photos") == nil, "foreign folders are not recognised")
let folders = [AuditPlan.folderName(for: day.addingTimeInterval(-40 * 86_400)), AuditPlan.folderName(for: day.addingTimeInterval(-3 * 86_400)), "Holiday photos", "Guardian notes"]
check(AuditPlan.expired(folders: folders, keepDays: 30, now: day) == [folders[0]], "retention deletes only old Guardian folders")
check(AuditPlan.expired(folders: folders, keepDays: 0, now: day).isEmpty, "keep forever deletes nothing")
check(AuditPlan.expired(folders: ["Holiday photos"], keepDays: 7, now: day).isEmpty, "retention never touches other folders")
check(AuditPlan.videoFileName(segment: 1) == "video.mov" && AuditPlan.videoFileName(segment: 2) == "video-2.mov", "video segment names")
check(AuditPlan.photoFileName(attempt: 3, ext: "heic") == "attempt-03.heic", "photo names are zero padded")
let big = CameraFormat(width: 1760, height: 1328, fps: 30)
check(AuditPlan.videoMBPerMinute(big, quality: .highest) > AuditPlan.videoMBPerMinute(big, quality: .low), "better quality means bigger files")
check(AppSettings.auditEnabled == false || ProcessInfo.processInfo.environment["GUARDIAN_TEST_KEEP_PREFS"] != nil, "audit recording is off by default")
check(AppSettings.startMinimized == false || ProcessInfo.processInfo.environment["GUARDIAN_TEST_KEEP_PREFS"] != nil, "start minimized is off by default")
check(AppSettings.auditVideoQuality == .highest && AppSettings.auditSnapshotQuality == .highest, "all qualities default to the highest")
check(AppSettings.auditFolder.path.hasSuffix("Movies/Guardian"), "default recordings folder is ~/Movies/Guardian")
AppSettings.auditVideoQuality = .standard
check(AppSettings.auditVideoQuality == .standard, "a quality choice survives a save")
AppSettings.auditVideoQuality = .highest

print(failures == 0 ? "PASS  \(count) checks" : "\(failures) of \(count) checks failed")
exit(failures == 0 ? 0 : 1)
