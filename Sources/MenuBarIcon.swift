// MenuBarIcon.swift
// The status-bar padlock: open and in the system menu-bar colour (white or black, like the
// other icons) when unlocked, closed and red when locked. When the state changes the shackle
// swings shut (or open) and the colour fades over a third of a second. The timer only runs during that moment, so the icon costs nothing at rest.

import AppKit

final class MenuBarIcon {

    private weak var button: NSStatusBarButton?

    /// 0 = unlocked (open, blue), 1 = locked (closed, red).
    private var progress: CGFloat = 0
    private var from: CGFloat = 0
    private var to: CGFloat = 0
    private var startedAt = Date()
    private var timer: Timer?
    private var hasShown = false

    private static let duration: TimeInterval = 0.32
    private static let red  = NSColor(srgbRed: 1.00, green: 0.30, blue: 0.36, alpha: 1)

    init(button: NSStatusBarButton?) {
        self.button = button
    }

    /// Shows the padlock for the given state. The first call is instant; later calls animate.
    func show(locked: Bool) {
        let target: CGFloat = locked ? 1 : 0
        button?.setAccessibilityLabel(locked ? "Guardian, locked" : "Guardian, unlocked")
        guard hasShown else {
            hasShown = true
            progress = target
            to = target
            render()
            return
        }
        guard target != to else { return }
        from = progress
        to = target
        startedAt = Date()
        startTimer()
    }

    // MARK: – Animation

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let raw = min(1, CGFloat(Date().timeIntervalSince(startedAt) / Self.duration))
        let eased = raw * raw * (3 - 2 * raw)              // smoothstep
        progress = from + (to - from) * eased
        render()
        if raw >= 1 {
            timer?.invalidate()
            timer = nil
        }
    }

    private func render() {
        guard let button else { return }
        if progress <= 0.001 {
            // At rest and unlocked: a template, so macOS tints it like every other menu-bar icon.
            button.image = Self.image(progress: 0, base: .black, template: true)
        } else {
            let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let base = dark ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.10, alpha: 1)
            button.image = Self.image(progress: progress, base: base, template: false)
        }
    }

    // MARK: – Drawing

    /// A padlock drawn with Core Graphics. `progress` blends open/`base` colour (0) into closed/red (1).
    static func image(progress p: CGFloat, base: NSColor, template: Bool) -> NSImage {
        let open = 1 - p
        let color = blend(base, red, p)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            color.setFill()
            color.setStroke()

            // body
            let body = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 1.0, width: 11, height: 7.5),
                                    xRadius: 2.2, yRadius: 2.2)
            body.fill()

            // shackle: left leg stays on the body, the right leg lifts off it when open
            let r: CGFloat = 3.3
            let cx: CGFloat = 9
            let baseY: CGFloat = 8.5
            let arcY: CGFloat = 11.0          // same height open or closed, so the icon never grows
            let path = NSBezierPath()
            path.lineWidth = 1.7
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: cx - r, y: baseY))
            path.line(to: NSPoint(x: cx - r, y: arcY))
            path.appendArc(withCenter: NSPoint(x: cx, y: arcY), radius: r,
                           startAngle: 180, endAngle: 0, clockwise: true)
            path.line(to: NSPoint(x: cx + r, y: baseY + open * 2.2))
            path.stroke()

            // keyhole punched out of the body
            ctx.setBlendMode(.clear)
            NSBezierPath(ovalIn: NSRect(x: 8.0, y: 3.9, width: 2.0, height: 2.0)).fill()
            return true
        }
        image.isTemplate = template
        return image
    }

    private static func blend(_ from: NSColor, _ to: NSColor, _ t: CGFloat) -> NSColor {
        // Grey colours have no RGB components until converted.
        guard let a = from.usingColorSpace(.sRGB), let b = to.usingColorSpace(.sRGB) else { return to }
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                       alpha: 1)
    }
}
