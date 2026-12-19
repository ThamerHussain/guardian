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
    }

    private static var defaults: UserDefaults { .standard }

    private static func unit(_ key: String) -> Double? {
        defaults.object(forKey: key) == nil ? nil : min(1, max(0, defaults.double(forKey: key)))
    }

    private static func integer(_ key: String) -> Int? {
        defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
    }

    private static func store(_ value: Double, for key: String) {
        defaults.set(min(1, max(0, value)), forKey: key)
    }
}
