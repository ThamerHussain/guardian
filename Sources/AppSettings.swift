// AppSettings.swift
// Everything Guardian remembers, stored in UserDefaults.

import Foundation

enum AppSettings {

    // MARK: – Accent colour

    static let defaultAccentHue = 0.83
    static let defaultAccentSaturation = 1.0
    static let defaultAccentBrightness = 0.684

    static var accentHue: Double {
        get { unit(Key.hue) ?? defaultAccentHue }
        set { store(newValue, for: Key.hue) }
    }

    static var accentSaturation: Double {
        get { unit(Key.saturation) ?? legacyAccent?.saturation ?? defaultAccentSaturation }
        set { store(newValue, for: Key.saturation) }
    }

    static var accentBrightness: Double {
        get { unit(Key.brightness) ?? legacyAccent?.brightness ?? defaultAccentBrightness }
        set { store(newValue, for: Key.brightness) }
    }

    /// Early versions saved one "tone" value instead of saturation and brightness.
    static func accent(fromLegacyTone tone: Double) -> (saturation: Double, brightness: Double) {
        let t = min(1, max(0, tone))
        return t <= 0.5 ? (t * 2, 1) : (1, 1 - 0.84 * (t - 0.5) * 2)
    }

    private static var legacyAccent: (saturation: Double, brightness: Double)? {
        unit(Key.legacyTone).map(accent(fromLegacyTone:))
    }

    // MARK: – Shortcut

    static var lockShortcut: Shortcut {
        get {
            let code = integer(Key.shortcutCode) ?? integer(Key.oldShortcutCode)
            let mods = integer(Key.shortcutMods) ?? integer(Key.oldShortcutMods)
            guard let code, let mods else { return .standard }
            return Shortcut(keyCode: UInt32(code), modifiers: UInt32(mods))
        }
        set {
            defaults.set(Int(newValue.keyCode), forKey: Key.shortcutCode)
            defaults.set(Int(newValue.modifiers), forKey: Key.shortcutMods)
        }
    }

    // MARK: – Launch

    /// Off by default: opening Guardian shows its window. On: it starts in the menu bar only.
    static var startMinimized: Bool {
        get { flag(Key.startMinimized, default: false) }
        set { defaults.set(newValue, forKey: Key.startMinimized) }
    }

    // MARK: – Audit recording (all off by default; nothing is recorded until the user turns it on)

    static var auditEnabled: Bool {
        get { flag(Key.auditEnabled, default: false) }
        set { defaults.set(newValue, forKey: Key.auditEnabled) }
    }
    static var auditVideo: Bool {
        get { flag(Key.auditVideo, default: true) }
        set { defaults.set(newValue, forKey: Key.auditVideo) }
    }
    static var auditVideoQuality: VideoQuality {
        get { choice(Key.auditVideoQuality, default: .highest) }
        set { defaults.set(newValue.rawValue, forKey: Key.auditVideoQuality) }
    }
    static var auditSnapshots: Bool {
        get { flag(Key.auditSnapshots, default: true) }
        set { defaults.set(newValue, forKey: Key.auditSnapshots) }
    }
    static var auditSnapshotQuality: SnapshotQuality {
        get { choice(Key.auditSnapshotQuality, default: .highest) }
        set { defaults.set(newValue.rawValue, forKey: Key.auditSnapshotQuality) }
    }
    static var auditKeep: KeepFor {
        get { defaults.object(forKey: Key.auditKeep) == nil ? .forever : (KeepFor(rawValue: defaults.integer(forKey: Key.auditKeep)) ?? .forever) }
        set { defaults.set(newValue.rawValue, forKey: Key.auditKeep) }
    }
    /// nil = the best built-in camera.
    static var auditCameraID: String? {
        get { defaults.string(forKey: Key.auditCameraID) }
        set { defaults.set(newValue, forKey: Key.auditCameraID) }
    }
    /// Where recordings go. Defaults to ~/Movies/Guardian.
    static var auditFolder: URL {
        get { defaults.string(forKey: Key.auditFolder).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AuditPlan.defaultFolder }
        set { defaults.set(newValue.path, forKey: Key.auditFolder) }
    }
    static var auditFolderIsDefault: Bool { defaults.string(forKey: Key.auditFolder) == nil }
    static func resetAuditFolder() { defaults.removeObject(forKey: Key.auditFolder) }

    // MARK: – Storage

    private enum Key {
        static let hue = "accentHue"
        static let saturation = "accentSaturation"
        static let brightness = "accentBrightness"
        static let legacyTone = "accentTone"
        static let shortcutCode = "lockShortcutCode"
        static let shortcutMods = "lockShortcutMods"
        static let oldShortcutCode = "keyboardUnlockKeyCode"
        static let oldShortcutMods = "keyboardUnlockKeyMods"
        static let startMinimized = "startMinimized"
        static let auditEnabled = "auditEnabled"
        static let auditVideo = "auditVideo"
        static let auditVideoQuality = "auditVideoQuality"
        static let auditSnapshots = "auditSnapshots"
        static let auditSnapshotQuality = "auditSnapshotQuality"
        static let auditKeep = "auditKeepDays"
        static let auditCameraID = "auditCameraID"
        static let auditFolder = "auditFolder"
    }

    private static var defaults: UserDefaults { .standard }

    private static func unit(_ key: String) -> Double? {
        defaults.object(forKey: key) == nil ? nil : min(1, max(0, defaults.double(forKey: key)))
    }

    private static func flag(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? value : defaults.bool(forKey: key)
    }

    private static func choice<T: RawRepresentable>(_ key: String, default value: T) -> T where T.RawValue == String {
        defaults.string(forKey: key).flatMap(T.init(rawValue:)) ?? value
    }

    private static func integer(_ key: String) -> Int? {
        defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
    }

    private static func store(_ value: Double, for key: String) {
        defaults.set(min(1, max(0, value)), forKey: key)
    }
}
