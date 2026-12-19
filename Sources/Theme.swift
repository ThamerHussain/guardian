// Theme.swift
// Guardian's look: calm, flat, static. One dark surface, soft cards, a single accent per state.
// Nothing animates, so the window costs no CPU when idle.

import SwiftUI
import AppKit

// MARK: – Palette

enum Neon {
    static let cyan    = Color(red: 0.36, green: 0.85, blue: 1.00)
    static let violet  = Color(red: 0.55, green: 0.40, blue: 1.00)
    static let green   = Color(red: 0.36, green: 1.00, blue: 0.66)
    static let red     = Color(red: 1.00, green: 0.36, blue: 0.48)
    static let text    = Color(red: 0.93, green: 0.94, blue: 1.00)
    static let dim     = Color(red: 0.58, green: 0.60, blue: 0.70)

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Window background, for AppKit.
    static let nsBg = NSColor(srgbRed: 0.063, green: 0.067, blue: 0.086, alpha: 1)
}

// MARK: – Accent colour

private struct AccentKey: EnvironmentKey { static let defaultValue = Neon.cyan }

extension EnvironmentValues {
    /// The user's chosen accent colour. Buttons and switches read this.
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

/// The accent colour, as hue, saturation and brightness (the same model as the colour field).
struct AccentStyle: Equatable {
    var hue: Double
    var saturation: Double
    var brightness: Double

    static let `default` = AccentStyle(hue: AppSettings.defaultAccentHue,
                                       saturation: AppSettings.defaultAccentSaturation,
                                       brightness: AppSettings.defaultAccentBrightness)

    /// The picked colour. Deep shades are lifted just enough toward white to stay legible on the
    /// dark window, so what you pick is what every control, text and the dot show.
    var color: Color { Color(Self.legible(hue: hue, saturation: saturation, brightness: brightness)) }
    /// A neighbouring hue for gradients.
    var companion: Color {
        Color(Self.legible(hue: (hue + 0.14).truncatingRemainder(dividingBy: 1), saturation: saturation, brightness: brightness))
    }

    /// WCAG relative luminance of an sRGB colour.
    private static func luminance(_ c: NSColor) -> Double {
        func lin(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    /// Minimum luminance of an accent against the near-black window (about 3.5:1 contrast).
    private static let minLuminance = 0.045

    static func legible(hue: Double, saturation: Double, brightness: Double) -> NSColor {
        let base = NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        guard let c = base.usingColorSpace(.sRGB) else { return base }
        if luminance(c) >= minLuminance { return c }
        // Mix toward white in small steps until it is bright enough.
        var t = 0.0
        var mixed = c
        while t < 1, luminance(mixed) < minLuminance {
            t += 0.02
            mixed = NSColor(srgbRed: c.redComponent + (1 - c.redComponent) * t,
                            green: c.greenComponent + (1 - c.greenComponent) * t,
                            blue: c.blueComponent + (1 - c.blueComponent) * t, alpha: 1)
        }
        return mixed
    }
    /// The window surface: near-black with a hint of the accent (neutral if the accent is whitish).
    var surface: Color { Color(hue: hue, saturation: 0.34 * saturation, brightness: 0.10) }

    /// A quiet text colour: grey with a hint of the accent hue.
    var muted: Color { Color(hue: hue, saturation: 0.20 * saturation, brightness: 0.68) }

    /// Text colour that stays readable on top of the accent.
    var onAccent: Color {
        let c = Self.legible(hue: hue, saturation: saturation, brightness: brightness)
        let lum = 0.299 * Double(c.redComponent) + 0.587 * Double(c.greenComponent) + 0.114 * Double(c.blueComponent)
        return lum > 0.58 ? Color.black.opacity(0.85) : Color.white
    }
}

private struct OnAccentKey: EnvironmentKey { static let defaultValue = Color.black.opacity(0.85) }
private struct MutedKey: EnvironmentKey { static let defaultValue = Neon.dim }

extension EnvironmentValues {
    /// Text colour for use on top of the accent.
    var onAccent: Color {
        get { self[OnAccentKey.self] }
        set { self[OnAccentKey.self] = newValue }
    }
    /// Quiet text, tinted to the accent.
    var muted: Color {
        get { self[MutedKey.self] }
        set { self[MutedKey.self] = newValue }
    }
}

// MARK: – Card

private struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

extension View {
    /// A flat rounded card on the dark window surface.
    func card() -> some View { modifier(CardModifier()) }
}

// MARK: – Controls

struct PillButtonStyle: ButtonStyle {
    /// nil = follow the user's accent colour.
    var tint: Color?
    var prominent = false
    var wide = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent

    func makeBody(configuration: Configuration) -> some View {
        let tint = self.tint ?? accent
        let onProminent = self.tint == nil ? onAccent : Color.black.opacity(0.85)
        return configuration.label
            .font(Neon.rounded(12, .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: !wide, vertical: false)
            .foregroundColor(prominent ? onProminent : tint)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(
                Capsule().fill(prominent ? tint : tint.opacity(configuration.isPressed ? 0.22 : 0.10))
            )
            .overlay(Capsule().strokeBorder(tint.opacity(prominent ? 0 : 0.45), lineWidth: 1))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
    }
}

/// A switch drawn by hand. The native one turns grey whenever its window isn't frontmost;
/// this keeps the accent colour in every window state.
struct AccentSwitchStyle: ToggleStyle {
    @Environment(\.accent) private var accent

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn ? accent : Color.white.opacity(0.14))
                    .frame(width: 46, height: 28)
                Circle()
                    .fill(configuration.isOn ? Color.white : Color.white.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .padding(3)
            }
            .animation(.easeInOut(duration: 0.15), value: configuration.isOn)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Toggle")
        .accessibilityValue(configuration.isOn ? "on" : "off")
        .accessibilityAddTraits(.isButton)
    }
}

/// A shortcut drawn as separate keys: ⌃ ⌥ ⌘ Z.
struct KeyCaps: View {
    let text: String
    @Environment(\.accent) private var accent

    private var keys: [String] {
        var out: [String] = []
        var rest = ""
        for ch in text {
            if "⌃⌥⇧⌘".contains(ch) { out.append(String(ch)) } else { rest.append(ch) }
        }
        if !rest.isEmpty { out.append(rest) }
        return out
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(Neon.text)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(accent.opacity(0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(accent.opacity(0.30), lineWidth: 1))
            }
        }
    }
}

// MARK: – Lock mark

/// An inverted U. `open` lifts it and shortens the right leg, so the padlock reads as unlocked.
struct Shackle: Shape {
    var open: CGFloat
    var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = rect.width / 2
        p.move(to: CGPoint(x: 0, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addArc(center: CGPoint(x: r, y: r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        p.addLine(to: CGPoint(x: rect.width, y: rect.height - open * 12))
        return p
    }
}

/// The app's one piece of artwork: a ring and a line-drawn padlock. Static; it only
/// animates once, when the state changes.
struct LockMark: View {
    var locked: Bool
    var tint: Color
    /// Second colour of the ring gradient.
    var tint2: Color = Neon.violet

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [tint.opacity(locked ? 0.30 : 0.16), tint.opacity(0.02)],
                                     center: .center, startRadius: 0, endRadius: 110))
            Circle()
                .strokeBorder(AngularGradient(colors: [tint, tint2, tint.opacity(locked ? 0.65 : 0.2), tint],
                                              center: .center),
                              lineWidth: locked ? 3.5 : 2.5)
            Circle()
                .inset(by: 18)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)

            ZStack {
                Shackle(open: locked ? 0 : 1)
                    .stroke(LinearGradient(colors: [.white, tint], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .frame(width: 42, height: 36)
                    .offset(y: locked ? -27 : -40)
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.95), tint.opacity(0.85)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 68, height: 52)
                    .offset(y: 8)
                // keyhole
                VStack(spacing: 0) {
                    Circle().frame(width: 9, height: 9)
                    RoundedRectangle(cornerRadius: 1.5).frame(width: 4, height: 11)
                }
                .foregroundColor(Color.black.opacity(0.55))
                .offset(y: 8)
            }
            .shadow(color: tint.opacity(0.35), radius: 14)
        }
        .frame(width: 184, height: 184)
        .animation(.easeInOut(duration: 0.3), value: locked)
    }
}


// MARK: – Accent dot and picker

/// A small dot in the accent colour. Click it to open the picker.
struct AccentDot: View {
    var color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2))
            .padding(5)
            .shadow(color: color.opacity(0.6), radius: 5)
            .contentShape(Circle())
    }
}

/// A colour field: pick brightness and saturation in a square for the chosen hue, and the hue on a
/// rainbow slider. Presets and a live preview sit above it.
struct AccentPicker: View {
    @Binding var hue: Double
    @Binding var saturation: Double
    @Binding var brightness: Double
    var onReset: () -> Void

    /// (hue, saturation, brightness) presets. The last one is a near-white.
    private static let presets: [(Double, Double, Double)] = [
        (0.53, 0.58, 1), (0.62, 0.58, 1), (0.74, 0.58, 1), (0.86, 0.58, 1),
        (0.98, 0.58, 1), (0.10, 0.58, 1), (0.40, 0.58, 1), (0.53, 0.08, 1)
    ]
    private let fieldWidth: CGFloat = 232
    private let fieldHeight: CGFloat = 150
    private let barHeight: CGFloat = 16
    private let knob: CGFloat = 20

    private var style: AccentStyle { AccentStyle(hue: hue, saturation: saturation, brightness: brightness) }

    var body: some View {
        VStack(spacing: 16) {
            Text("ACCENT")
                .font(Neon.rounded(10, .semibold))
                .tracking(3)
                .foregroundColor(style.muted)

            LockMark(locked: false, tint: style.color, tint2: style.companion)
                .scaleEffect(0.46)
                .frame(width: 88, height: 88)

            HStack(spacing: 9) {
                ForEach(Array(Self.presets.enumerated()), id: \.offset) { _, preset in
                    let swatch = AccentStyle(hue: preset.0, saturation: preset.1, brightness: preset.2)
                    let selected = abs(preset.0 - hue) < 0.011 && abs(preset.1 - saturation) < 0.03 && abs(preset.2 - brightness) < 0.03
                    Button { hue = preset.0; saturation = preset.1; brightness = preset.2 } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(Color.white.opacity(selected ? 0.95 : 0), lineWidth: 2).padding(-4))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Saturation / brightness square for the current hue.
            ZStack(alignment: .topLeading) {
                ColorSquare(hue: hue, width: fieldWidth, height: fieldHeight)
                Circle()
                    .fill(style.color)
                    .frame(width: knob, height: knob)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                    .offset(x: CGFloat(saturation) * fieldWidth - knob / 2,
                            y: CGFloat(1 - brightness) * fieldHeight - knob / 2)
            }
            .frame(width: fieldWidth, height: fieldHeight)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                saturation = Double(min(1, max(0, value.location.x / fieldWidth)))
                brightness = Double(1 - min(1, max(0, value.location.y / fieldHeight)))
            })

            // Hue slider.
            ZStack(alignment: .leading) {
                HueBar(width: fieldWidth, height: barHeight)
                Circle()
                    .fill(Color(hue: hue, saturation: 1, brightness: 1))
                    .frame(width: barHeight + 6, height: barHeight + 6)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                    .offset(x: CGFloat(hue) * fieldWidth - (barHeight + 6) / 2)
            }
            .frame(width: fieldWidth, height: barHeight + 6)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                hue = Double(min(1, max(0, value.location.x / fieldWidth)))
            })

            Button("Reset", action: onReset)
                .buttonStyle(.plain)
                .font(Neon.rounded(11, .medium))
                .foregroundColor(style.muted)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(width: 280)
        .background(style.surface)
        .preferredColorScheme(.dark)
    }
}

// MARK: – Colour field rendering

/// HSB to RGB, each 0...1.
private func rgb(hue h: Double, saturation s: Double, brightness v: Double) -> (Double, Double, Double) {
    let hh = (h - h.rounded(.down)) * 6
    let i = Int(hh) % 6
    let f = hh - Double(Int(hh))
    let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
    switch i {
    case 0: return (v, t, p)
    case 1: return (q, v, p)
    case 2: return (p, v, t)
    case 3: return (p, q, v)
    case 4: return (t, p, v)
    default: return (v, p, q)
    }
}

/// Renders a width x height bitmap at 2x by evaluating `color` at every pixel, so the gradient is
/// perfectly smooth (no blocks, no banding).
private func renderBitmap(width: CGFloat, height: CGFloat, color: (Double, Double) -> (Double, Double, Double)) -> NSImage {
    let scale = 2
    let w = Int(width) * scale, h = Int(height) * scale
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let data = rep.bitmapData else { return NSImage(size: NSSize(width: width, height: height)) }
    let stride = rep.bytesPerRow
    for y in 0..<h {
        for x in 0..<w {
            let (r, g, b) = color((Double(x) + 0.5) / Double(w), (Double(y) + 0.5) / Double(h))
            let o = y * stride + x * 4
            data[o] = UInt8(max(0, min(255, (r * 255).rounded())))
            data[o + 1] = UInt8(max(0, min(255, (g * 255).rounded())))
            data[o + 2] = UInt8(max(0, min(255, (b * 255).rounded())))
            data[o + 3] = 255
        }
    }
    rep.size = NSSize(width: width, height: height)
    let image = NSImage(size: NSSize(width: width, height: height))
    image.addRepresentation(rep)
    return image
}

/// The saturation (left to right) and brightness (bottom to top) square for one hue. It takes
/// only `hue`, so dragging the knob never re-renders it.
private struct ColorSquare: View {
    let hue: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Image(nsImage: renderBitmap(width: width, height: height) { sx, sy in
            rgb(hue: hue, saturation: sx, brightness: 1 - sy)
        })
        .interpolation(.high)
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}

/// The rainbow slider behind the hue knob.
private struct HueBar: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Image(nsImage: renderBitmap(width: width, height: height) { sx, _ in
            rgb(hue: sx, saturation: 1, brightness: 1)
        })
        .interpolation(.high)
        .frame(width: width, height: height)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}
