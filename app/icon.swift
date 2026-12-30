// Draws the app icon: the ring of list colors around a check mark. Usage: swift icon.swift out.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func rgb(_ h: Int) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }

func draw(_ px: Int) -> Data {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  let g = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.current = g
  g.cgContext.scaleBy(x: Double(px) / 1024, y: Double(px) / 1024)
  let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = .black.withAlphaComponent(0.28); shadow.shadowBlurRadius = 24; shadow.shadowOffset = NSSize(width: 0, height: -10 * Double(px) / 1024)
  shadow.set(); rgb(0xF3F4F7).setFill(); plate.fill()
  NSGraphicsContext.restoreGraphicsState()
  NSGradient(starting: rgb(0xFFFFFF), ending: rgb(0xDFE3EA))!.draw(in: plate, angle: -90)
  let c = NSPoint(x: 512, y: 512)
  let slices: [(Int, Double)] = [(0x0A84FF, 0.30), (0xFF9F0A, 0.22), (0x30D158, 0.17), (0xBF5AF2, 0.13), (0xFF375F, 0.10), (0x40C8E0, 0.08)]
  var at = 90.0
  for (color, share) in slices {
    let p = NSBezierPath()
    p.lineWidth = 92
    p.appendArc(withCenter: c, radius: 258, startAngle: at - 1.6, endAngle: at - share * 360 + 1.6, clockwise: true)
    rgb(color).setStroke(); p.stroke()
    at -= share * 360
  }
  let check = NSBezierPath()
  check.lineWidth = 64; check.lineCapStyle = .round; check.lineJoinStyle = .round
  check.move(to: NSPoint(x: 414, y: 512)); check.line(to: NSPoint(x: 484, y: 440)); check.line(to: NSPoint(x: 614, y: 590))
  rgb(0x1D2330).setStroke(); check.stroke()
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
  try draw(s).write(to: out.appendingPathComponent("icon_\(s)x\(s).png"))
  try draw(s * 2).write(to: out.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
