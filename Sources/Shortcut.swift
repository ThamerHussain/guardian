// Shortcut.swift
// A global keyboard shortcut: a hardware key code plus modifier flags.
// Modifier values use the Carbon bit layout because that is what the hot-key API expects.

import Foundation

struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    enum Modifier {
        static let command: UInt32 = 1 << 8
        static let shift: UInt32   = 1 << 9
        static let option: UInt32  = 1 << 11
        static let control: UInt32 = 1 << 12
    }

    /// ⌃⌥⌘Z
    static let standard = Shortcut(keyCode: 0x06,
                                   modifiers: Modifier.control | Modifier.option | Modifier.command)

    /// A shortcut needs a modifier so it can't be hit by typing; function keys may stand alone.
    var isUsable: Bool { modifiers != 0 || keyCode >= 0x60 }

    /// The modifier glyphs, in the order macOS shows them.
    var glyphs: String {
        let order: [(UInt32, String)] = [(Modifier.control, "⌃"), (Modifier.option, "⌥"),
                                         (Modifier.shift, "⇧"), (Modifier.command, "⌘")]
        return order.filter { modifiers & $0.0 != 0 }.map(\.1).joined()
    }

    var keyName: String { Shortcut.name(forKeyCode: keyCode) }

    /// For example "⌃⌥⌘Z".
    var label: String { glyphs + keyName }

    // MARK: – Key names

    /// US-layout names for key codes 0...47, indexed by code. "§" marks the unused code 10.
    private static let typingKeys = Array("asdfhgzxcv§bqweryt123465=97-80]ou[ip↩lj'k;\\,/nm.")

    private static let otherKeys: [UInt32: String] = [
        0x30: "⇥", 0x31: "Space", 0x33: "⌫", 0x35: "⎋",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12"
    ]

    static func name(forKeyCode code: UInt32) -> String {
        if let named = otherKeys[code] { return named }
        if Int(code) < typingKeys.count, typingKeys[Int(code)] != "§" {
            return String(typingKeys[Int(code)]).uppercased()
        }
        return "Key \(String(code, radix: 16, uppercase: true))"
    }
}
