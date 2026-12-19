// make_icon.swift — draws the Guardian app icon: a dark plate, a gradient ring and a padlock,
// the same artwork as the app window.
// Usage: swift scripts/make_icon.swift <output.png> [hue saturation brightness]   (0...1; defaults to the app's default accent)
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0),
      let ctx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no bitmap context") }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let args = CommandLine.arguments
func arg(_ i: Int, _ fallback: Double) -> Double { args.count > i ? (Double(args[i]) ?? fallback) : fallback }
let hue = arg(2, 0.83), sat = arg(3, 1.0), bri = arg(4, 0.684)

func luminance(_ c: NSColor) -> Double {
    func lin(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
}
/// Same legibility rule as the app: very dark shades are lifted toward white until readable.
func legible(_ h: Double, _ s: Double, _ b: Double) -> NSColor {
    let base = NSColor(hue: h, saturation: s, brightness: b, alpha: 1).usingColorSpace(.sRGB)!
    var t = 0.0, mixed = base
    while t < 1, luminance(mixed) < 0.045 {
        t += 0.02
        mixed = NSColor(srgbRed: base.redComponent + (1 - base.redComponent) * t,
                        green: base.greenComponent + (1 - base.greenComponent) * t,
                        blue: base.blueComponent + (1 - base.blueComponent) * t, alpha: 1)
    }
    return mixed
}
let accent = legible(hue, sat, bri)
let companion = legible((hue + 0.14).truncatingRemainder(dividingBy: 1), sat, bri)
let center = CGPoint(x: size / 2, y: size / 2)

// MARK: plate
let inset: CGFloat = 100
let plate = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset),
                         xRadius: 184, yRadius: 184)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: NSColor.black.withAlphaComponent(0.5).cgColor)
rgb(0.07, 0.07, 0.10).setFill(); plate.fill()
cg.restoreGState()

cg.saveGState()
plate.addClip()
NSGradient(colors: [rgb(0.11, 0.12, 0.17), rgb(0.05, 0.05, 0.08)])!.draw(in: plate.bounds, angle: -90)
// soft glow behind the lock
NSGradient(colors: [accent.withAlphaComponent(0.20), accent.withAlphaComponent(0.0)])!
    .draw(fromCenter: center, radius: 0, toCenter: center, radius: 400, options: [])
cg.restoreGState()

// top edge highlight
cg.saveGState()
plate.addClip()
let rim = NSBezierPath(roundedRect: NSRect(x: inset + 1.5, y: inset + 1.5, width: size - 2 * inset - 3, height: size - 2 * inset - 3),
                       xRadius: 183, yRadius: 183)
rim.lineWidth = 3
NSColor.white.withAlphaComponent(0.10).setStroke(); rim.stroke()
cg.restoreGState()

// MARK: ring (angular gradient drawn as short arcs)
func lerp(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
    let x = a.usingColorSpace(.sRGB)!, y = b.usingColorSpace(.sRGB)!
    return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * t,
                   green: x.greenComponent + (y.greenComponent - x.greenComponent) * t,
                   blue: x.blueComponent + (y.blueComponent - x.blueComponent) * t,
                   alpha: x.alphaComponent + (y.alphaComponent - x.alphaComponent) * t)
}
// stops: accent -> companion -> accent (faded) -> accent, like the ring in the app
let stops: [(CGFloat, NSColor)] = [(0.0, accent), (0.33, companion), (0.66, accent.withAlphaComponent(0.25)), (1.0, accent)]
func ringColor(_ t: CGFloat) -> NSColor {
    for i in 0..<stops.count - 1 where t >= stops[i].0 && t <= stops[i + 1].0 {
        return lerp(stops[i].1, stops[i + 1].1, (t - stops[i].0) / (stops[i + 1].0 - stops[i].0))
    }
    return accent
}
let ringRadius: CGFloat = 318
let segments = 360
cg.saveGState()
for i in 0..<segments {
    let a0 = CGFloat(i) / CGFloat(segments) * 360 - 90
    let a1 = a0 + 360 / CGFloat(segments) + 0.8
    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: ringRadius, startAngle: a0, endAngle: a1)
    arc.lineWidth = 26
    arc.lineCapStyle = .butt
    ringColor(CGFloat(i) / CGFloat(segments)).setStroke()
    arc.stroke()
}
cg.restoreGState()
// faint inner ring
let inner = NSBezierPath(ovalIn: NSRect(x: center.x - 268, y: center.y - 268, width: 536, height: 536))
inner.lineWidth = 3
NSColor.white.withAlphaComponent(0.07).setStroke(); inner.stroke()
// inner fill
cg.saveGState()
NSBezierPath(ovalIn: NSRect(x: center.x - 305, y: center.y - 305, width: 610, height: 610)).addClip()
NSGradient(colors: [accent.withAlphaComponent(0.26), accent.withAlphaComponent(0.03)])!
    .draw(fromCenter: center, radius: 0, toCenter: center, radius: 305, options: [])
cg.restoreGState()

// MARK: padlock (closed)
cg.saveGState()
cg.translateBy(x: 0, y: -18)
cg.setShadow(offset: .zero, blur: 46, color: accent.withAlphaComponent(0.5).cgColor)

let bodyRect = NSRect(x: center.x - 112, y: center.y - 112, width: 224, height: 172)
let body = NSBezierPath(roundedRect: bodyRect, xRadius: 38, yRadius: 38)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.97), accent.withAlphaComponent(0.88)])!.draw(in: body, angle: -90)

cg.setShadow(offset: .zero, blur: 0, color: nil)
// shackle
let shackleW: CGFloat = 140
let r = shackleW / 2
let legTop = bodyRect.maxY + 46
let shackle = NSBezierPath()
shackle.lineWidth = 26
shackle.lineCapStyle = .round
shackle.lineJoinStyle = .round
shackle.move(to: NSPoint(x: center.x - r, y: bodyRect.maxY - 6))
shackle.line(to: NSPoint(x: center.x - r, y: legTop))
shackle.appendArc(withCenter: NSPoint(x: center.x, y: legTop), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
shackle.line(to: NSPoint(x: center.x + r, y: bodyRect.maxY - 6))
cg.saveGState()
cg.setShadow(offset: .zero, blur: 30, color: accent.withAlphaComponent(0.45).cgColor)
lerp(NSColor.white, accent, 0.35).setStroke()
shackle.stroke()
cg.restoreGState()

// keyhole
rgb(0.07, 0.07, 0.10, 0.62).setFill()
NSBezierPath(ovalIn: NSRect(x: center.x - 20, y: bodyRect.midY + 4, width: 40, height: 40)).fill()
NSBezierPath(roundedRect: NSRect(x: center.x - 8, y: bodyRect.midY - 38, width: 16, height: 48), xRadius: 6, yRadius: 6).fill()
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png encode failed") }
try! png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
