// Draws the disk image's background: the app's ring, unrolled into an arrow to Applications.
// Usage: swift dmg-background.swift <folder>   Writes background.png and background@2x.png.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 680, height: 440)
// Icon centers, measured from the top left. Keep these the same as in dmg.sh.
let app = NSPoint(x: 170, y: 440 - 225), folder = NSPoint(x: 510, y: 440 - 225)
func rgb(_ h: Int, _ a: Double = 1) -> NSColor {
  NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a)
}
let colors: [(Int, Double)] = [(0x0A84FF, 0.24), (0xFF9F0A, 0.22), (0x30D158, 0.18), (0xBF5AF2, 0.14), (0xFF375F, 0.12), (0x40C8E0, 0.10)]

func center(_ s: String, _ font: NSFont, _ color: NSColor, top: Double) {
  let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
  t.draw(at: NSPoint(x: (size.width - t.size().width) / 2, y: size.height - top - t.size().height))
}

func draw() {
  let c = NSGraphicsContext.current!.cgContext
  // Finder draws icon names in black or white, depending on the Mac. Both are readable on these mid tones.
  NSGradient(starting: rgb(0x5A6DE0), ending: rgb(0x7F67D9))!.draw(in: NSRect(origin: .zero, size: size), angle: -25)
  for (i, r) in [120.0, 190, 260, 330, 400, 470].enumerated() {
    let p = NSBezierPath(ovalIn: NSRect(x: folder.x - r, y: folder.y - r, width: r * 2, height: r * 2))
    p.lineWidth = 26
    rgb(0xFFFFFF, 0.05 - Double(i) * 0.007).setStroke()
    p.stroke()
  }
  center("Drag to Applications", .systemFont(ofSize: 27, weight: .bold), .white, top: 32)
  center("Then open Reminders Backup from there", .systemFont(ofSize: 14), rgb(0xFFFFFF, 0.92), top: 68)

  // Where the app lands. Open at the bottom, to leave room for the folder's name.
  let ring = NSBezierPath()
  ring.appendArc(withCenter: folder, radius: 82, startAngle: -40, endAngle: 220)
  ring.lineWidth = 3
  ring.lineCapStyle = .round
  ring.setLineDash([1, 9], count: 2, phase: 0)
  rgb(0xFFFFFF, 0.75).setStroke()
  ring.stroke()

  // The ribbon: a curve cut into the ring's colors.
  let a = NSPoint(x: app.x + 78, y: app.y + 12), b = NSPoint(x: folder.x - 112, y: folder.y + 12)
  let c1 = NSPoint(x: a.x + 40, y: a.y + 62), c2 = NSPoint(x: b.x - 40, y: b.y + 62)
  func at(_ t: Double) -> NSPoint {
    let u = 1 - t
    func f(_ p: Double, _ q: Double, _ r: Double, _ s: Double) -> Double { u * u * u * p + 3 * u * u * t * q + 3 * u * t * t * r + t * t * t * s }
    return NSPoint(x: f(a.x, c1.x, c2.x, b.x), y: f(a.y, c1.y, c2.y, b.y))
  }
  func piece(_ from: Double, _ to: Double) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: at(from))
    for i in 1...24 { p.line(to: at(from + (to - from) * Double(i) / 24)) }
    return p
  }
  let end = at(1), before = at(0.97), dx = Double(end.x - before.x), dy = Double(end.y - before.y)
  let length = (dx * dx + dy * dy).squareRoot(), ux = dx / length, uy = dy / length
  func head(_ grow: Double) -> NSBezierPath {
    let p = NSBezierPath()
    func corner(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: Double(end.x) + x * ux - y * uy, y: Double(end.y) + x * uy + y * ux) }
    p.move(to: corner(26, 0)); p.line(to: corner(-6, 21)); p.line(to: corner(-6, -21)); p.close()
    p.lineJoinStyle = .round
    p.lineWidth = grow
    return p
  }
  c.saveGState()
  c.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: rgb(0x1B1F4A, 0.45).cgColor)
  c.beginTransparencyLayer(auxiliaryInfo: nil)
  NSColor.white.set()
  let casing = piece(0, 1)
  casing.lineWidth = 24; casing.lineCapStyle = .round; casing.stroke()
  head(12).stroke(); head(12).fill()
  c.endTransparencyLayer()
  c.restoreGState()
  var from = 0.0
  for (i, (color, share)) in colors.enumerated() {
    let p = piece(from + (i == 0 ? 0 : 0.006), min(1, from + share - (i == colors.count - 1 ? 0 : 0.006)))
    p.lineWidth = 15
    rgb(color).setStroke()
    p.stroke()
    from += share
  }
  rgb(colors.last!.0).set()
  head(3).stroke(); head(3).fill()

  // The step people would otherwise get stuck on.
  let note = NSRect(x: 90, y: 26, width: 500, height: 50)
  rgb(0x1B1F4A, 0.34).setFill()
  NSBezierPath(roundedRect: note, xRadius: 12, yRadius: 12).fill()
  center("macOS blocks the first launch. To allow it, go to", .systemFont(ofSize: 12.5), .white, top: 440 - 76 + 8)
  center("System Settings > Privacy & Security > Open Anyway", .systemFont(ofSize: 12.5, weight: .semibold), .white, top: 440 - 76 + 25)
}

for (scale, name) in [(1, "background.png"), (2, "background@2x.png")] {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  draw()
  NSGraphicsContext.restoreGraphicsState()
  try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
