import SwiftUI

/// The menu bar icon. It shows that automatic backups are on, and changes when one is running or has failed.
enum MenuBar {
  static let enabledKey = "showInMenuBar", argument = "--menu-bar"
  static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
  /// macOS started the app at login, so it shows the icon and no window.
  static var startedAtLogin: Bool { CommandLine.arguments.contains(argument) }

  enum State {
    case working, backingUp, problem
    var label: String {
      switch self {
      case .working: "Reminders Backup"
      case .backingUp: "Reminders Backup, backing up"
      case .problem: "Reminders Backup, needs attention"
      }
    }
  }

  /// The app's ring in one color, so macOS can match it to the menu bar.
  static func icon(_ state: State) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.set()
      let c = NSPoint(x: 9, y: 9)
      var at = 90.0
      for share in [0.40, 0.33, 0.27] {
        let p = NSBezierPath()
        p.lineWidth = 2
        p.appendArc(withCenter: c, radius: 7, startAngle: at - 9, endAngle: at - share * 360 + 9, clockwise: true)
        p.stroke()
        at -= share * 360
      }
      let m = NSBezierPath()
      m.lineWidth = 1.7; m.lineCapStyle = .round; m.lineJoinStyle = .round
      switch state {
      case .working:
        m.move(to: NSPoint(x: 6.2, y: 9)); m.line(to: NSPoint(x: 8.2, y: 7)); m.line(to: NSPoint(x: 11.9, y: 11.2))
      case .backingUp:
        m.move(to: NSPoint(x: 9, y: 12)); m.line(to: NSPoint(x: 9, y: 6.3))
        m.move(to: NSPoint(x: 6.7, y: 8.4)); m.line(to: NSPoint(x: 9, y: 6.1)); m.line(to: NSPoint(x: 11.3, y: 8.4))
      case .problem:
        m.move(to: NSPoint(x: 9, y: 12.2)); m.line(to: NSPoint(x: 9, y: 9))
        NSBezierPath(ovalIn: NSRect(x: 8, y: 5.1, width: 2, height: 2)).fill()
      }
      m.stroke()
      return true
    }
    image.isTemplate = true
    return image
  }

  // MARK: Starting at login

  private static let label = (Bundle.main.bundleIdentifier ?? "") + ".menubar"
  static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")

  /// Only the file is written: macOS reads it at the next login. Loading it now would open a second copy at once.
  static func startAtLogin(_ on: Bool) throws {
    let fm = FileManager.default
    guard on else {
      if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
      return
    }
    let job: [String: Any] = [
      // "open" starts it the way Finder would, in the background and hidden.
      "Label": label, "ProgramArguments": ["/usr/bin/open", "-g", "-j", "-a", Bundle.main.bundlePath, "--args", argument], "RunAtLoad": true,
      "AssociatedBundleIdentifiers": [Bundle.main.bundleIdentifier ?? ""],
    ]
    if NSDictionary(contentsOf: file).map({ $0.isEqual(to: job) }) ?? false { return }
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: file, options: .atomic)
  }

  // MARK: Windows

  @MainActor static var hasWindow: Bool { NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) } }

  /// With a window open, the app has a Dock icon. With only the menu bar icon, it doesn't.
  @MainActor static func showInDock() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
  }
}

struct MenuBarMenu: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openWindow) private var openWindow
  @Environment(\.openSettings) private var openSettings

  var body: some View {
    if !model.isReady {
      Text("Not Set Up Yet")
    } else {
      Text(model.isBackingUp ? "Backing Up…" : model.latest.map { "Last Backup: " + time($0.date) } ?? "No Backups Yet")
      Text(next)
    }
    if let version = model.availableUpdate { Link("Version \(version) Is Available…", destination: Updates.page) }
    Divider()
    Button("Back Up Now") {
      Task {
        await model.backUp()
        // These are explained in the window.
        if model.errorMessage != nil || model.smallBackup != nil { open() }
      }
    }
    .disabled(!model.canBackUp)
    Button("Show Backups in Finder") { model.show(model.folder) }.disabled(model.folder == nil || model.folderMissing)
    Divider()
    Button("Open Reminders Backup", action: open)
    Button("Settings…") {
      MenuBar.showInDock()
      openSettings()
    }
    Divider()
    Button("Quit Reminders Backup") { NSApp.terminate(nil) }
  }

  private var next: String {
    if model.scheduleNeedsApproval { return "Automatic Backups Need Your Approval" }
    if model.scheduleProblem != nil || model.folderMissing { return "Automatic Backup Didn’t Run" }
    if model.schedule.frequency == .off { return "Automatic Backups Are Off" }
    guard let date = model.nextBackup, date > .now else { return "Next Backup: Within an Hour" }
    return "Next Backup: " + date.formatted(date: .abbreviated, time: .omitted)
  }

  private func time(_ d: Date) -> String {
    let at = d.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDateInToday(d) { return "Today, " + at }
    if Calendar.current.isDateInYesterday(d) { return "Yesterday, " + at }
    return d.formatted(date: .abbreviated, time: .omitted)
  }

  private func open() {
    MenuBar.showInDock()
    openWindow(id: "main")
  }
}
