// Draws the disk image's background: the app's ring, unrolled into an arrow to Applications, and how to allow the app.
// Usage: swift dmg-background.swift <folder> [shortcut]
// Writes background.png and background@2x.png, and gives the shortcut file its icon.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 680, height: 600)
// Icon centers, measured from the top left. Keep these the same as in dmg.sh.
let app = NSPoint(x: 170, y: 600 - 212), folder = NSPoint(x: 510, y: 600 - 212)
func rgb(_ h: Int, _ a: Double = 1) -> NSColor {
  NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a)
}
let colors: [(Int, Double)] = [(0x0A84FF, 0.24), (0xFF9F0A, 0.22), (0x30D158, 0.18), (0xBF5AF2, 0.14), (0xFF375F, 0.12), (0x40C8E0, 0.10)]

let ink = rgb(0x1D2145), indigo = rgb(0x5A6DE0)

@discardableResult func text(_ s: String, _ font: NSFont, _ color: NSColor, x: Double, top: Double) -> NSSize {
  let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
  t.draw(at: NSPoint(x: x, y: size.height - top - t.size().height))
  return t.size()
}

/// A step number in a circle.
func badge(_ n: String, x: Double, top: Double, fill: NSColor, color: NSColor, _ d: Double) {
  let r = NSRect(x: x, y: size.height - top - d, width: d, height: d)
  fill.setFill()
  NSBezierPath(ovalIn: r).fill()
  let t = NSAttributedString(string: n, attributes: [.font: NSFont.systemFont(ofSize: d * 0.6, weight: .bold), .foregroundColor: color])
  t.draw(at: NSPoint(x: r.midX - t.size().width / 2, y: r.midY - t.size().height / 2))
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
  badge("1", x: 166, top: 40, fill: .white, color: indigo, 32)
  text("Drag to Applications", .systemFont(ofSize: 28, weight: .bold), .white, x: 210, top: 38)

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

  // Allowing the app. The card is light because Finder writes the shortcut's name in black.
  let card = NSBezierPath(roundedRect: NSRect(x: 28, y: 26, width: 624, height: 252), xRadius: 18, yRadius: 18)
  c.saveGState()
  c.setShadow(offset: CGSize(width: 0, height: -4), blur: 18, color: rgb(0x1B1F4A, 0.35).cgColor)
  rgb(0xF7F8FD).setFill()
  card.fill()
  c.restoreGState()
  badge("2", x: 50, top: 342, fill: indigo, color: .white, 28)
  text("First time only: allow the app", .systemFont(ofSize: 20, weight: .bold), ink, x: 90, top: 343)
  let steps = [("a", "Open Reminders Backup. When macOS says", "“Not Opened”, click Done."), ("b", "Double-click this shortcut to open Settings.", ""), ("c", "Click Open Anyway, then confirm.", "")]
  var top = 386.0
  for (n, one, two) in steps {
    badge(n, x: 54, top: top, fill: rgb(0xDDE1F8), color: indigo, 20)
    text(one, .systemFont(ofSize: 14), ink, x: 90, top: top + 1)
    if !two.isEmpty { text(two, .systemFont(ofSize: 14), ink, x: 90, top: top + 19) }
    top += two.isEmpty ? 29 : 47
  }

  // What to look for in Settings.
  let row = NSRect(x: 50, y: 42, width: 356, height: 48)
  rgb(0xFFFFFF).setFill(); rgb(0xD5D8E6).setStroke()
  let frame = NSBezierPath(roundedRect: row, xRadius: 9, yRadius: 9)
  frame.lineWidth = 1; frame.fill(); frame.stroke()
  text("“Reminders Backup” was blocked", .systemFont(ofSize: 12.5), ink, x: 62, top: size.height - row.midY - 8)
  let button = NSRect(x: 298, y: row.midY - 12, width: 96, height: 24)
  rgb(0xE6E8F1).setFill()
  NSBezierPath(roundedRect: button, xRadius: 6, yRadius: 6).fill()
  text("Open Anyway", .systemFont(ofSize: 12.5, weight: .medium), ink, x: 307, top: size.height - row.midY - 8)
  let halo = NSBezierPath(roundedRect: button.insetBy(dx: -4, dy: -4), xRadius: 9, yRadius: 9)
  halo.lineWidth = 2.5
  rgb(0xFF9F0A).setStroke()
  halo.stroke()
}

/// The shortcut's icon: a shield on a plate shaped like the app's.
func shortcutIcon() -> NSImage {
  NSImage(size: NSSize(width: 512, height: 512), flipped: false) { _ in
    let plate = NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 412, height: 412), xRadius: 92, yRadius: 92)
    NSGradient(starting: rgb(0x7B8DF5), ending: rgb(0x4A5CD0))!.draw(in: plate, angle: -90)
    let s = NSBezierPath()
    s.move(to: NSPoint(x: 256, y: 396))
    s.curve(to: NSPoint(x: 366, y: 352), controlPoint1: NSPoint(x: 290, y: 372), controlPoint2: NSPoint(x: 328, y: 356))
    s.curve(to: NSPoint(x: 256, y: 116), controlPoint1: NSPoint(x: 372, y: 232), controlPoint2: NSPoint(x: 330, y: 150))
    s.curve(to: NSPoint(x: 146, y: 352), controlPoint1: NSPoint(x: 182, y: 150), controlPoint2: NSPoint(x: 140, y: 232))
    s.curve(to: NSPoint(x: 256, y: 396), controlPoint1: NSPoint(x: 184, y: 356), controlPoint2: NSPoint(x: 222, y: 372))
    s.close()
    NSColor.white.setFill()
    s.fill()
    let k = NSBezierPath()
    k.lineWidth = 30; k.lineCapStyle = .round; k.lineJoinStyle = .round
    k.move(to: NSPoint(x: 206, y: 262)); k.line(to: NSPoint(x: 242, y: 226)); k.line(to: NSPoint(x: 310, y: 304))
    rgb(0x4A5CD0).setStroke()
    k.stroke()
    return true
  }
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
if CommandLine.arguments.count > 2 {
  guard NSWorkspace.shared.setIcon(shortcutIcon(), forFile: CommandLine.arguments[2]) else { fatalError("The shortcut's icon couldn't be set.") }
}
