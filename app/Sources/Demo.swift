#if TESTING
import SwiftUI

/// Made-up data for screenshots, and an engine check. Left out of normal builds.
enum Demo {
  static let args = CommandLine.arguments

  static func rows(_ b: Backup) -> [RestoreRow] {
    b.document.lists.enumerated().map { i, l in
      RestoreRow(id: l.id, name: l.name, color: l.color, toAdd: [3, 0, 5, 1, 0, 2, 0, 4][i % 8], present: 4, createsList: i == 2)
    }
  }

  static func document(_ day: Date, _ scale: Double) -> BackupDocument {
    let lists: [(String, String, Int)] = [
      ("Home", "#FF9500", 34), ("Work", "#007AFF", 52), ("Groceries", "#34C759", 21), ("Travel", "#AF52DE", 18), ("Health", "#FF2D55", 12),
      ("Garden", "#30B0C7", 9), ("Books to Read", "#A2845E", 27), ("Birthdays", "#FFCC00", 16), ("Car", "#FF3B30", 5), ("Studio", "#5856D6", 14),
    ]
    let samples: [(String, String?, String?, String?, Int)] = [
      ("Water the plants", nil, "2027-01-04", "FREQ=WEEKLY;INTERVAL=1", 0),
      ("Renew home insurance", "Compare two quotes first. The policy number is in the blue folder.", "2027-02-01T09:00:00", "FREQ=YEARLY;INTERVAL=1", 1),
      ("Fix the kitchen tap", nil, nil, nil, 0), ("Order new light bulbs", "Warm white, E27", "2027-01-09", nil, 0),
      ("Service the boiler", nil, "2027-03-15", "FREQ=MONTHLY;INTERVAL=6", 0), ("Measure the hallway", nil, nil, nil, 0),
      ("Call the electrician", "Ask about the outside socket", "2027-01-05T14:30:00", nil, 5),
    ]
    return BackupDocument(
      exportedAt: ISO8601DateFormatter().string(from: day), timeZone: "Europe/London", redactedValues: 0, includesCompleted: false,
      lists: lists.enumerated().map { i, l in
        ListRecord(name: l.0, id: "L\(i)", account: "iCloud", color: l.1, reminders: (0..<Int(Double(l.2) * scale)).map { n in
          let s = samples[n % samples.count]
          return ReminderRecord(
            id: "\(i)-\(n)", externalId: "", title: s.0, completed: false, priority: s.4, repeatRules: s.3.map { [$0] } ?? [], alarms: [],
            due: s.2, dueAllDay: s.2.map { !$0.contains("T") }, notes: s.1)
        })
      })
  }

  /// --demo <overview|backup|restore|welcome|settings> <light|dark>
  @MainActor static func start(_ model: AppModel) {
    if let i = args.firstIndex(of: "--live"), args.count > i + 2 { return live(model, args[i + 1], args[i + 2]) }
    guard let i = args.firstIndex(of: "--demo"), args.count > i + 2 else { return }
    model.appearance = Appearance(rawValue: args[i + 2]) ?? .system
    let screen = args[i + 1]
    NSApp.activate()
    let backups = [(0, 1.0), (31, 0.94), (61, 0.9), (92, 0.8)].map { days, scale in
      let d = Date.now.addingTimeInterval(-86400 * Double(days))
      return Backup(url: URL(fileURLWithPath: "/tmp/demo/\(days)"), document: document(d, scale))
    }
    model.loadDemo(backups, ready: screen != "welcome")
    if screen == "backup" { model.selection = .backup(backups[0].id); model.selectedList = "L0" }
    if screen == "restore" { model.selection = .backup(backups[1].id); model.restoring = backups[1] }
    if screen == "settings" { NSApp.windows.first?.contentViewController = NSHostingController(rootView: SettingsView().environment(model)) }
    Task {
      try? await Task.sleep(for: .seconds(2))
      let main = NSApp.windows.first { $0.isVisible }
      print("WINDOW \((main?.attachedSheet ?? main)?.windowNumber ?? 0) \(main?.windowNumber ?? 0)")
      fflush(stdout)
      if let w = main?.attachedSheet ?? main, let v = w.contentView?.superview ?? w.contentView, args.count > i + 3,
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 3]))
      }
      try? await Task.sleep(for: .seconds(3))
      exit(0)
    }
  }

  /// --live <folder> <picture>: backs up real reminders through the interface. The picture shows real data.
  @MainActor private static func live(_ model: AppModel, _ folder: String, _ picture: String) {
    model.folder = URL(fileURLWithPath: folder)
    Task {
      await model.reload()
      await model.backUp()
      print("ready", model.isReady, "saved", model.backups.count, "open", model.latest?.openCount ?? 0, "error", model.errorMessage ?? "none")
      try? await Task.sleep(for: .seconds(2))
      if let v = NSApp.windows.first(where: \.isVisible)?.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: picture))
      }
      exit(0)
    }
  }

  /// --engine-test <folder>: backs up twice, prunes, and previews. Never restores.
  static func runEngineTest() -> Bool {
    guard let i = args.firstIndex(of: "--engine-test"), args.count > i + 1 else { return false }
    let folder = URL(fileURLWithPath: args[i + 1])
    Task.detached {
      do {
        let e = Engine()
        guard await e.requestAccess() else { print("no access"); exit(1) }
        let open = await e.snapshot(includeCompleted: false, blankPasswords: true)
        let all = await e.snapshot(includeCompleted: true, blankPasswords: true)
        let a = try Files.write(open, to: folder), b = try Files.write(all, to: folder)
        print("open", open.openCount, "all", all.openCount + all.completedCount, "blanked", all.redactedValues ?? 0, a.url.lastPathComponent, b.url.lastPathComponent)
        for (name, separate) in [("current", false), ("separate", true)] {
          let r = try await e.preview(all, separate: separate, openOnly: false)
          print("preview", name, "add", r.reduce(0) { $0 + $1.toAdd }, "present", r.reduce(0) { $0 + $1.present }, "new lists", r.filter(\.createsList).count)
        }
        Files.prune(folder, keep: 1)
        print("after prune:", Files.backups(in: folder, known: []).map(\.url.lastPathComponent))
        exit(0)
      } catch { print("failed:", error.localizedDescription); exit(1) }
    }
    dispatchMain()
  }
}
#endif
