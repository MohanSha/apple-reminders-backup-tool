#if TESTING
import SwiftUI

/// --media <folder>: captures the app with made-up data, for the README pictures. Never touches Reminders.
@MainActor
enum DemoMedia {
  /// Makes the restore sheet open on its finished page.
  static var showRestored = false
  private static var stills: [String: NSImage] = [:]

  static func run(_ model: AppModel, _ folder: URL) async {
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard let main = NSApp.windows.first(where: \.isVisible) else { exit(1) }
    main.setContentSize(NSSize(width: 940, height: 640))
    main.center()
    // Windows in the background are drawn grey, so each picture waits until the app is in front.
    func front() async {
      for i in 0..<10 where i == 0 || !NSApp.isActive || !(main.isKeyWindow || main.attachedSheet?.isKeyWindow == true) {
        NSApp.activate(ignoringOtherApps: true)
        (main.attachedSheet ?? main).makeKeyAndOrderFront(nil)
        await wait(0.3)
      }
      if !NSApp.isActive { print("Not in front: run this again without using other apps.") }
    }
    func backup(_ days: Int, _ scale: Double) -> Backup {
      let d = Date.now.addingTimeInterval(-86400 * Double(days))
      return Backup(url: URL(fileURLWithPath: "/tmp/demo/\(days)"), document: Demo.document(d, scale))
    }
    let old = [backup(7, 0.97), backup(14, 0.94), backup(21, 0.9), backup(28, 0.8)], today = backup(0, 1)

    for theme in [Appearance.dark, .light] {
      let t = theme.rawValue
      model.loadDemo([today] + old, ready: true)
      model.appearance = theme
      model.selection = .backup(old[1].id)
      await front()
      model.restoring = old[1]
      await wait(1.8)
      await front()
      if let sheet = main.attachedSheet { save("sheet-\(t)", over(main, sheet), folder) }
      model.restoring = nil
      await wait(0.8)
      let menu = NSApp.mainMenu?.items.first?.submenu
      if let i = menu?.items.firstIndex(where: { $0.keyEquivalent == "," }) { menu?.performActionForItem(at: i) }
      await wait(1.2)
      if let w = NSApp.windows.first(where: { $0.isVisible && $0 !== main && $0.attachedSheet == nil && $0.styleMask.contains(.titled) }) {
        save("settings-\(t)", shot(w), folder)
        w.close()
      }
      await front()
      model.selection = .overview
      await wait(0.8)
      await front()
      save("overview-\(t)", shot(main), folder)
    }

    // The demo's own scenes, in light mode.
    model.demoState(working: false, backups: old)
    await front()
    await wait(1)
    save("1-before", shot(main), folder)
    await front()
    model.demoState(working: true, backups: old)
    for i in 0..<8 { await wait(0.06); save("2-working-\(i)", shot(main), folder) }
    model.demoState(working: false, backups: [today] + old)
    for i in 0..<16 { await wait(0.06); save(String(format: "3-saved-%02d", i), shot(main), folder) }
    await wait(1)
    await front()
    save("4-saved", shot(main), folder)
    model.selection = .backup(today.id); model.selectedList = "L0"
    await wait(1)
    await front()
    save("5-backup", shot(main), folder)
    model.selectedList = "L3"
    await wait(0.8)
    await front()
    save("6-list", shot(main), folder)
    model.restoring = today
    await wait(1.5)
    await front()
    if let s = main.attachedSheet { save("7-restore", over(main, s), folder) }
    model.restoring = nil
    await wait(0.8)
    showRestored = true
    model.restoring = today
    await wait(1.5)
    await front()
    if let s = main.attachedSheet { save("8-restored", over(main, s), folder) }
    demo(folder)
    preview(folder)
    exit(0)
  }

  private static func shot(_ w: NSWindow) -> NSImage {
    let v = w.contentView!.superview ?? w.contentView!
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    let image = NSImage(size: v.bounds.size)
    image.addRepresentation(rep)
    return image
  }

  /// A window with its sheet, where macOS puts it.
  private static func over(_ main: NSWindow, _ sheet: NSWindow) -> NSImage {
    let base = shot(main), top = shot(sheet)
    let at = NSPoint(x: sheet.frame.minX - main.frame.minX, y: sheet.frame.minY - main.frame.minY)
    return draw(base.size) {
      base.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
      NSColor.black.withAlphaComponent(0.18).setFill()
      NSBezierPath(roundedRect: NSRect(origin: .zero, size: base.size), xRadius: 10, yRadius: 10).fill()
      let r = NSRect(origin: at, size: top.size), path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
      NSGraphicsContext.saveGraphicsState()
      let shadow = NSShadow()
      shadow.shadowColor = .black.withAlphaComponent(0.4); shadow.shadowBlurRadius = 24; shadow.shadowOffset = NSSize(width: 0, height: -8)
      shadow.set(); NSColor.gray.setFill(); path.fill()
      NSGraphicsContext.restoreGraphicsState()
      path.addClip()
      top.draw(in: r)
    }
  }

  static func draw(_ size: NSSize, scale: Double = 2, _ body: () -> Void) -> NSImage {
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    body()
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
  }

  // MARK: Pictures

  /// demo.gif: the scenes, joined by a moving pointer. Only the pixels that change are stored, which keeps it small.
  private static func demo(_ folder: URL) {
    let margin = 30.0, size = NSSize(width: 1000, height: 700)
    var frames: [(NSBitmapImageRep, Double)] = [], pointer = NSPoint(x: 760, y: 480)
    func add(_ still: String, _ delay: Double, press: Bool = false) {
      guard let picture = stills[still] else { return }
      let image = draw(size, scale: 1) {
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor(srgbRed: 0.91, green: 0.925, blue: 0.95, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        let r = NSRect(origin: NSPoint(x: margin, y: margin), size: picture.size)
        NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).addClip()
        picture.draw(in: r)
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).setClip()
        let at = NSPoint(x: margin + pointer.x, y: size.height - margin - pointer.y)
        if press {
          NSColor.black.withAlphaComponent(0.18).setFill()
          NSBezierPath(ovalIn: NSRect(x: at.x - 15, y: at.y - 15, width: 30, height: 30)).fill()
        }
        let c = NSCursor.arrow, k = 1.4, w = c.image.size.width * k, h = c.image.size.height * k
        c.image.draw(in: NSRect(x: at.x - c.hotSpot.x * k, y: at.y - h + c.hotSpot.y * k, width: w, height: h))
      }
      if let rep = image.representations.first as? NSBitmapImageRep { frames.append((rep, delay)) }
    }
    func click(_ still: String, _ x: Double, _ y: Double) {
      let from = pointer
      for i in 1...12 {
        let t = Double(i) / 12, e = t * t * (3 - 2 * t)
        pointer = NSPoint(x: from.x + (x - from.x) * e, y: from.y + (y - from.y) * e)
        add(still, 0.04)
      }
      add(still, 0.16, press: true)
    }
    add("1-before", 1.2)
    click("1-before", 600, 208)
    for i in 0..<8 { add("2-working-\(i)", 0.06) }
    add("2-working-7", 0.5)
    for i in 0..<16 { add(String(format: "3-saved-%02d", i), 0.07) }
    add("4-saved", 1.4)
    click("4-saved", 113, 128)
    add("5-backup", 1.1)
    click("5-backup", 271, 146)
    add("6-list", 1.3)
    click("6-list", 538, 26)
    add("7-restore", 1.8)
    click("7-restore", 635, 602)
    add("8-restored", 2.4)

    guard let file = CGImageDestinationCreateWithURL(folder.appendingPathComponent("demo.gif") as CFURL, "com.compuserve.gif" as CFString, frames.count, nil) else { return }
    CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    var last: [UInt8]?
    for (rep, delay) in frames {
      let count = rep.bytesPerRow * rep.pixelsHigh, data = rep.bitmapData!
      let now = Array(UnsafeBufferPointer(start: data, count: count))
      if let last {
        var changed = false
        for p in stride(from: 0, to: count, by: 4) {
          if now[p] == last[p] && now[p + 1] == last[p + 1] && now[p + 2] == last[p + 2] {
            data[p] = 0; data[p + 1] = 0; data[p + 2] = 0; data[p + 3] = 0
          } else { changed = true }
        }
        if !changed { data[3] = 255; data[0] = now[0]; data[1] = now[1]; data[2] = now[2] }
      }
      last = now
      CGImageDestinationAddImage(file, rep.cgImage!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay, kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
    }
    CGImageDestinationFinalize(file)
    keepFrames(folder.appendingPathComponent("demo.gif"))
    print("demo:", frames.count, "frames,", frames.reduce(0) { $0 + $1.1 }, "seconds")
  }

  /// macOS marks every frame "clear after showing", which would make a browser flash. This changes it to "keep".
  private static func keepFrames(_ url: URL) {
    guard var d = try? Data(contentsOf: url) else { return }
    func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 7) + 1) }
    func skipBlocks(_ i: inout Int) { while d[i] != 0 { i += Int(d[i]) + 1 }; i += 1 }
    var i = 13 + table(d[10])
    while i < d.count, d[i] != 0x3B {
      if d[i] == 0x21 {
        if d[i + 1] == 0xF9 { d[i + 3] = (d[i + 3] & 0b1110_0011) | 0b0000_0100 }
        i += 2
      } else {
        i += 10 + table(d[i + 9]) + 1
      }
      skipBlocks(&i)
    }
    try? d.write(to: url)
  }

  /// social-preview.png: what links to the project show. 1280 by 640, as GitHub asks.
  private static func preview(_ folder: URL) {
    guard let app = stills["overview-light"] else { return }
    let size = NSSize(width: 1280, height: 640)
    save("social-preview", draw(size, scale: 1) {
      NSGraphicsContext.current?.imageInterpolation = .high
      NSGradient(starting: NSColor(srgbRed: 0.11, green: 0.14, blue: 0.2, alpha: 1), ending: NSColor(srgbRed: 0.17, green: 0.22, blue: 0.32, alpha: 1))!
        .draw(in: NSRect(origin: .zero, size: size), angle: 60)
      NSApp.applicationIconImage.draw(in: NSRect(x: 58, y: 500, width: 84, height: 84))
      func text(_ s: String, _ font: NSFont, _ color: NSColor, _ rect: NSRect, _ style: NSParagraphStyle = .default) {
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style, .kern: -font.pointSize * 0.02])
          .draw(with: rect, options: .usesLineFragmentOrigin)
      }
      text("Reminders Backup", .systemFont(ofSize: 28, weight: .semibold), .white, NSRect(x: 150, y: 520, width: 400, height: 40))
      // The landing page's headline. Change both together.
      let tight = NSMutableParagraphStyle()
      tight.lineHeightMultiple = 0.92
      text("Deleted an\nApple Reminder\nby accident?\nPut it back.", .systemFont(ofSize: 62, weight: .bold), .white, NSRect(x: 66, y: 8, width: 490, height: 340), tight)
      let r = NSRect(x: 580, y: 36, width: 834, height: 568), path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
      NSGraphicsContext.saveGraphicsState()
      let shadow = NSShadow()
      shadow.shadowColor = .black.withAlphaComponent(0.5); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -12)
      shadow.set(); NSColor.white.setFill(); path.fill()
      NSGraphicsContext.restoreGraphicsState()
      path.addClip()
      app.draw(in: r)
    }, folder)
  }

  static func save(_ name: String, _ image: NSImage, _ folder: URL) {
    stills[name] = image
    let rep = image.representations.first as? NSBitmapImageRep
    try? rep?.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
  }
}
#endif
