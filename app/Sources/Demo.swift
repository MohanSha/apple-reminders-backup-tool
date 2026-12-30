#if TESTING
import SwiftUI
import UserNotifications

/// Made-up data for screenshots, and an engine check. Left out of normal builds.
enum Demo {
  static let args = CommandLine.arguments
  /// So only one row opens its restore question.
  @MainActor static var didPick = false
  @MainActor private static var hasStarted = false
  /// The backup limit each time the schedule was updated.
  @MainActor static var limitsAtSchedule: [Int] = []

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
    let titles: [String: [String]] = [
      "Work": ["Send the project update", "Book a room for the review", "Prepare the slides", "Reply to the design team", "File expenses", "Plan next week"],
      "Groceries": ["Olive oil", "Oats", "Coffee beans", "Lemons", "Rice", "Yogurt", "Dish soap"],
      "Travel": ["Book train tickets", "Check passport dates", "Reserve the hotel", "Buy a travel adapter", "Download offline maps", "Share the itinerary", "Pack chargers", "Check in online", "Order currency", "Print the tickets", "Water the plants before leaving"],
      "Health": ["Book a dentist visit", "Refill the prescription", "Go for a run", "Stretch"],
      "Garden": ["Prune the roses", "Plant tulip bulbs", "Clean the greenhouse", "Order seeds"],
      "Books to Read": ["Middlemarch", "The Left Hand of Darkness", "Invisible Cities", "Beloved", "Dune", "Emma"],
      "Birthdays": ["Sam", "Priya", "Alex", "Grandma", "Jo", "Lee"], "Car": ["Rotate the tires", "Renew the parking permit", "Check the oil"],
      "Studio": ["Clean the brushes", "Order canvas", "Frame the prints", "Photograph new work"],
    ]
    return BackupDocument(
      exportedAt: ISO8601DateFormatter().string(from: day), timeZone: "Europe/London", redactedValues: 0, includesCompleted: false,
      lists: lists.enumerated().map { i, l in
        ListRecord(name: l.0, id: "L\(i)", account: "iCloud", color: l.1, reminders: (0..<Int(Double(l.2) * scale)).map { n in
          var s = samples[n % samples.count]
          if let own = titles[l.0] { s.0 = own[n % own.count]; s.1 = nil }
          return ReminderRecord(
            id: "\(i)-\(n)", externalId: "", title: s.0, completed: false, priority: s.4, repeatRules: s.3.map { [$0] } ?? [], alarms: [],
            due: s.2, dueAllDay: s.2.map { !$0.contains("T") }, notes: s.1)
        })
      })
  }

  /// --demo <overview|problem|backup|restore|welcome|settings|custom|blocked|update|asks|hover|pick|picked> <light|dark>
  @MainActor static func start(_ model: AppModel) {
    guard !hasStarted else { return }  // The window was closed and opened again.
    hasStarted = true
    if let i = args.firstIndex(of: "--live"), args.count > i + 2 { return live(model, args[i + 1], args[i + 2]) }
    if let i = args.firstIndex(of: "--tray-test"), args.count > i + 1 {
      Task {
        @MainActor func state(_ what: String) async {
          try? await Task.sleep(for: .seconds(1.2))
          let policy = NSApp.activationPolicy() == .regular ? "Dock icon" : "no Dock icon"
          print(what, "| window:", MenuBar.hasWindow, "|", policy, "| stays running:", model.staysRunning, "| starts at login:", FileManager.default.fileExists(atPath: MenuBar.file.path))
        }
        setvbuf(stdout, nil, _IONBF, 0)
        await model.use(URL(fileURLWithPath: args[i + 1]))
        await state("window open")
        for w in NSApp.windows where w.styleMask.contains(.titled) { w.close() }
        await state("window closed")
        await model.backUp()
        await state("backed up from the menu bar, \(model.backups.count) saved, icon: \(model.menuBarState)")
        if args.contains("--drag-out") { model.showsMenuBar = false; await state("dragged out (should have quit)") }
        MenuBar.showInDock()
        NSApp.windows.first { $0.styleMask.contains(.titled) }?.makeKeyAndOrderFront(nil)
        await state("window opened again")
        model.showsMenuBar = false
        await state("switched off")
        model.showsMenuBar = true
        await state("switched on")
        model.schedule.frequency = .off
        await state("automatic backups off")
        model.schedule.frequency = .weekly
        await state("weekly again")
        if args.contains("--leave") { return }
        try? Scheduled.update(on: false)
        try? MenuBar.startAtLogin(false)
        exit(0)
      }
      return
    }
    if let i = args.firstIndex(of: "--folder-test"), args.count > i + 1 {
      Task {
        limitsAtSchedule = []
        await model.use(URL(fileURLWithPath: args[i + 1]))
        print("found", model.backups.count, "limit when the schedule started", limitsAtSchedule.first ?? -1, "limit now", model.keep)
        exit(0)
      }
      return
    }
    if let i = args.firstIndex(of: "--agent-test"), args.count > i + 1 {
      model.folder = URL(fileURLWithPath: args[i + 1])
      Task {
        UserDefaults.standard.removeObject(forKey: Scheduled.problemKey)
        await model.reload()
        try? await Task.sleep(for: .seconds(8))
        await model.reload()
        print("background run reported:", model.scheduleProblem ?? "nothing", "| needs approval:", model.scheduleNeedsApproval, "| backups:", model.backups.count)
        if !args.contains("--leave") { try? Scheduled.update(on: false) }
        exit(0)
      }
      return
    }
    if let i = args.firstIndex(of: "--restore-test"), args.count > i + 2 {
      NSApp.activate()
      Task { await RestoreTest.run(model, URL(fileURLWithPath: args[i + 1]), args[i + 2]) }
      return
    }
    if let i = args.firstIndex(of: "--media"), args.count > i + 1 {
      NSApp.activate()
      model.demo = true
      Task { await DemoMedia.run(model, URL(fileURLWithPath: args[i + 1])) }
      return
    }
    guard let i = args.firstIndex(of: "--demo"), args.count > i + 2 else { return }
    model.appearance = Appearance(rawValue: args[i + 2]) ?? .system
    let screen = args[i + 1]
    NSApp.activate()
    let backups = [(0, 1.0), (31, 0.94), (61, 0.9), (92, 0.8)].map { days, scale in
      let d = Date.now.addingTimeInterval(-86400 * Double(days))
      return Backup(url: URL(fileURLWithPath: "/tmp/demo/\(days)"), document: document(d, scale))
    }
    model.loadDemo(backups, ready: screen != "welcome", problem: screen == "problem" ? "The backup folder can’t be found. If it’s on an external drive, connect it." : nil, blocked: screen == "blocked",
      update: screen == "update" ? "1.3.0" : nil, asks: screen == "asks")
    if screen == "custom" { model.schedule.frequency = .custom }
    if ["backup", "hover", "pick", "picked"].contains(screen) { model.selection = .backup(backups[0].id); model.selectedList = "L0" }
    if screen == "restore" { model.selection = .backup(backups[1].id); model.restoring = backups[1] }
    if ["settings", "custom", "blocked"].contains(screen) { NSApp.windows.first?.contentViewController = NSHostingController(rootView: SettingsView().environment(model)) }
    Task {
      try? await Task.sleep(for: .seconds(2))
      if screen == "picked" { print("clicked", RestoreTest.click("Restore")); try? await Task.sleep(for: .seconds(1.5)) }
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

  /// --alerts: allows quiet notifications for the test app, and lists the ones showing.
  static func runAlertsTest() -> Bool {
    guard args.contains("--alerts") else { return false }
    Task.detached {
      let allowed = await Alerts.requestAccess()
      let shown = await UNUserNotificationCenter.current().deliveredNotifications()
      print("allowed", allowed, "showing", shown.count, shown.map { $0.request.content.title + " | " + $0.request.content.body })
      exit(0)
    }
    dispatchMain()
  }

  /// --schedule-test: checks when backups are due and when to send an alert.
  static func runScheduleTest() -> Bool {
    guard args.contains("--schedule-test") else { return false }
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/London")!
    let f = DateFormatter()
    f.calendar = c; f.timeZone = c.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
    func d(_ s: String) -> Date { f.date(from: s)! }
    let cases: [(Schedule, String, String, Bool)] = [
      (.init(), "2027-01-01 18:00", "2027-01-07 23:59", false), (.init(), "2027-01-01 18:00", "2027-01-08 00:00", true),
      (.init(frequency: .off), "2020-01-01 00:00", "2027-01-01 00:00", false),
      (.init(frequency: .daily), "2027-01-01 23:00", "2027-01-02 00:30", true), (.init(frequency: .daily), "2027-01-01 01:00", "2027-01-01 23:00", false),
      (.init(frequency: .monthly), "2027-01-31 10:00", "2027-02-27 23:00", false), (.init(frequency: .monthly), "2027-01-31 10:00", "2027-02-28 00:00", true),
      (.init(frequency: .custom, count: 3, unit: .days), "2027-03-26 10:00", "2027-03-28 23:30", false),  // Clocks change on the 28th.
      (.init(frequency: .custom, count: 3, unit: .days), "2027-03-26 10:00", "2027-03-29 00:00", true),
      (.init(frequency: .custom, count: 2, unit: .weeks), "2027-01-01 10:00", "2027-01-15 00:00", true),
      (.init(frequency: .custom, count: 6, unit: .months), "2027-01-01 10:00", "2027-06-30 23:00", false),
      (.init(frequency: .custom, count: 0, unit: .days), "2027-01-01 10:00", "2027-01-01 11:00", false),
    ]
    var bad = 0
    for (i, x) in cases.enumerated() where x.0.isDue(last: d(x.1), now: d(x.2), calendar: c) != x.3 { bad += 1; print("FAIL case", i) }
    let now = Date.now
    for (last, want) in [(nil, true), (now - 3600, false), (now - 6.9 * 86400, false), (now - 7 * 86400, true), (now + 86400, true)] as [(Date?, Bool)]
    where Alerts.shouldSend(last: last, now: now) != want { bad += 1; print("FAIL alert after", last ?? "never") }
    for (a, b, want) in [("1.10.0", "1.9.0", true), ("1.1.1", "1.1.1", false), ("1.1.0", "1.1.1", false), ("2.0", "1.9.9", true), ("1.2", "1.1.1", true)]
    where Updates.isNewer(a, than: b) != want { bad += 1; print("FAIL newer", a, b) }
    for (tag, want) in [("v1.2.0", "1.2.0"), ("1.2", "1.2"), ("v1.2.0-beta", nil), ("latest", nil), ("1.2.0 <b>", nil), ("", nil)] as [(String, String?)]
    where Updates.version(from: tag) != want { bad += 1; print("FAIL tag", tag) }
    if !Schedule().isDue(last: nil) { bad += 1; print("FAIL no backups yet") }
    print(bad == 0 ? "schedule: \(cases.count + 17) passed" : "schedule: \(bad) FAILED")
    exit(bad == 0 ? 0 : 1)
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
