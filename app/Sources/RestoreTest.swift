#if TESTING
import AppKit
import EventKit

/// --restore-test <empty folder> <picture>: a real restore, using a temporary list that is removed afterwards.
/// It deletes only lists it created, and compares every other list before and after.
@MainActor
enum RestoreTest {
  nonisolated static let name = "Reminders Backup Test"
  static let store = EKEventStore()
  static var created: Set<String> = []
  static var failures = 0

  static func check(_ ok: Bool, _ what: String) {
    print(ok ? "PASS" : "FAIL", what)
    if !ok { failures += 1 }
  }

  static func run(_ model: AppModel, _ folder: URL, _ picture: String) async {
    setvbuf(stdout, nil, _IONBF, 0)
    guard model.access == .granted else { print("no access"); exit(1) }
    guard !store.calendars(for: .reminder).contains(where: { $0.title.hasPrefix(name) }) else {
      print("A list called “\(name)” already exists. Nothing was changed."); exit(1)
    }
    let before = await others(model)
    do { try await steps(model, folder, picture) } catch { check(false, "stopped: \(error.localizedDescription)") }
    removeLists()
    try? await Task.sleep(for: .seconds(1))
    store.reset()
    check(!store.calendars(for: .reminder).contains { $0.title.hasPrefix(name) }, "test lists removed")
    let after = await others(model)
    check(before == after, "all \(before.count) real lists identical (\(before.values.reduce(0) { $0 + $1.reminders.count }) reminders)")
    print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
  }

  private static func steps(_ model: AppModel, _ folder: URL, _ picture: String) async throws {
    let engine = model.engine
    try makeList()
    let doc = await engine.snapshot(includeCompleted: true, blankPasswords: false)
    guard let original = doc.lists.first(where: { $0.name == name }) else { throw Failure("The test list wasn’t backed up.") }
    check(original.reminders.count == 8, "8 test reminders backed up")
    _ = try Files.write(doc, to: folder)
    model.folder = folder
    await model.reload()
    guard let backup = model.latest else { throw Failure("The backup can’t be read.") }
    check(backup.document == doc, "backup file matches Reminders")
    let id = original.id, only: Set = [id]

    // One deleted reminder.
    guard let victim = await reminders(id).first(where: { $0.title == "All-day" }) else { throw Failure("No all-day reminder.") }
    try store.remove(victim, commit: true)
    try await Task.sleep(for: .seconds(1))
    var n = try await engine.restore(backup.document, only: only, separate: false, openOnly: false)
    check(n == 1, "one deleted reminder: added \(n)")
    await compare(model, original.reminders, "after one deletion")

    // Single reminders, including one of two that look the same.
    for title in ["Location alert", "Same twice", "Completed"] {
      guard let one = await reminders(id).first(where: { $0.title == title }) else { throw Failure("No “\(title)”.") }
      let left = await reminders(id).filter { $0.title == title }.map(\.calendarItemIdentifier).filter { $0 != one.calendarItemIdentifier }
      guard let record = original.reminders.first(where: { $0.title == title && !left.contains($0.id) }) else { throw Failure("No record of “\(title)”.") }
      try store.remove(one, commit: true)
      try await Task.sleep(for: .seconds(1))
      let first = try await engine.restore(record, in: original, from: backup.document), again = try await engine.restore(record, in: original, from: backup.document)
      check(first && !again, "single “\(title)”: restored once, then already there")
      try await Task.sleep(for: .milliseconds(500))
      store.reset()
    }
    await compare(model, original.reminders, "after three single restores")

    // The whole list deleted, then restored by pressing Return in the restore window.
    removeLists()
    try await Task.sleep(for: .seconds(1))
    let rows = try await engine.preview(backup.document, separate: false, openOnly: true).filter { $0.toAdd > 0 }
    guard rows.count == 1, rows[0].id == id, rows[0].createsList, rows[0].toAdd == 7 else {
      throw Failure("Expected only the test list to need restoring. Nothing was restored.")
    }
    check(true, "deleted list: only the test list needs restoring")
    model.selection = .backup(backup.id)
    model.restoring = backup
    try await Task.sleep(for: .seconds(3))
    snapshot(picture)
    pressReturn()
    try await Task.sleep(for: .seconds(1.5))
    pressReturn()
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(500))
      store.reset()
      if list(name) != nil { break }
    }
    try await Task.sleep(for: .seconds(1.5))
    snapshot(picture.replacingOccurrences(of: ".png", with: "-done.png"))
    claim()
    await compare(model, original.reminders.filter { !$0.completed }, "restored through the window")
    check(list(name).map { $0.source.title == original.account } ?? false, "list is in the same account")
    let color = await engine.snapshot(includeCompleted: false, blankPasswords: false).lists.first { $0.name == name }?.color
    check(color == original.color, "list color \(color ?? "none") matches")
    model.restoring = nil

    n = try await engine.restore(backup.document, only: only, separate: false, openOnly: false)
    check(n == 1, "completed reminder: added \(n)")
    await compare(model, original.reminders, "with the completed reminder")
    n = try await engine.restore(backup.document, only: only, separate: false, openOnly: false)
    check(n == 0, "restoring again: added \(n)")

    n = try await engine.restore(backup.document, only: only, separate: true, openOnly: false)
    claim()
    check(n == 8, "separate list: added \(n)")
    await compare(model, original.reminders, "in the separate list", list: name + " (Restored)")
  }

  // MARK: Test data, written with EventKit directly rather than the app's restore code

  private static func makeList() throws {
    let c = EKCalendar(for: .reminder, eventStore: store)
    c.title = name
    c.cgColor = CGColor(srgbRed: 1, green: 0.584, blue: 0, alpha: 1)
    c.source = store.defaultCalendarForNewReminders()?.source
    try store.saveCalendar(c, commit: true)
    created.insert(c.calendarIdentifier)
    func add(_ title: String, _ set: (EKReminder) -> Void) throws {
      let r = EKReminder(eventStore: store)
      r.title = title
      r.calendar = c
      set(r)
      try store.save(r, commit: false)
    }
    func day(_ m: Int, _ d: Int, _ h: Int? = nil) -> DateComponents {
      DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: h == nil ? nil : .current, year: 2035, month: m, day: d, hour: h, minute: h == nil ? nil : 30)
    }
    try add("Repeats on weekdays") { r in
      r.notes = "Two lines\nwith “quotes”, commas and émojis 🎉"
      r.priority = 1
      r.dueDateComponents = day(3, 5, 9)
      r.addRecurrenceRule(EKRecurrenceRule(
        recurrenceWith: .weekly, interval: 2, daysOfTheWeek: [EKRecurrenceDayOfWeek(.monday), EKRecurrenceDayOfWeek(.thursday)],
        daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: EKRecurrenceEnd(occurrenceCount: 10)))
      r.addAlarm(EKAlarm(relativeOffset: -900))
    }
    try add("All-day") { r in r.dueDateComponents = day(4, 6) }
    try add("Location alert") { r in
      let a = EKAlarm(), l = EKStructuredLocation(title: "Null Island")
      l.geoLocation = CLLocation(latitude: 0.5, longitude: 0.5)
      l.radius = 150
      a.structuredLocation = l
      a.proximity = .enter
      r.addAlarm(a)
    }
    try add("Dated alert") { r in
      r.dueDateComponents = day(5, 7, 14)
      r.addAlarm(EKAlarm(absoluteDate: Calendar.current.date(from: day(5, 7, 14))!))
      r.priority = 5
    }
    try add("Plain") { _ in }
    try add("Same twice") { r in r.notes = "Duplicate" }
    try add("Same twice") { r in r.notes = "Duplicate" }
    try add("Completed") { r in
      r.dueDateComponents = DateComponents(year: 2024, month: 1, day: 2)
      r.completionDate = Date(timeIntervalSince1970: 1_704_200_000)
    }
    try store.commit()
  }

  // MARK: Helpers

  private static func list(_ title: String) -> EKCalendar? { store.calendars(for: .reminder).first { $0.title == title } }

  /// Records lists the restore made. No list had these names when the test began.
  private static func claim() {
    store.reset()
    for t in [name, name + " (Restored)"] { if let c = list(t) { created.insert(c.calendarIdentifier) } }
  }

  private static func removeLists() {
    claim()
    for id in created { if let c = store.calendar(withIdentifier: id), c.title.hasPrefix(name) { try? store.removeCalendar(c, commit: true) } }
  }

  private static func reminders(_ list: String) async -> [EKReminder] {
    guard let c = store.calendar(withIdentifier: list) else { return [] }
    let p = store.predicateForReminders(in: [c])
    return await withCheckedContinuation { k in store.fetchReminders(matching: p) { k.resume(returning: $0 ?? []) } }
  }

  private static func others(_ model: AppModel) async -> [String: ListRecord] {
    var d: [String: ListRecord] = [:]
    for var l in await model.engine.snapshot(includeCompleted: true, blankPasswords: false).lists where !l.name.hasPrefix(name) {
      l.reminders.sort { $0.id < $1.id }
      d[l.id] = l
    }
    return d
  }

  /// Everything except IDs and the created and modified times, which Reminders sets itself.
  private static func plain(_ r: ReminderRecord) -> String {
    var r = r
    r.id = ""; r.externalId = ""; r.created = nil; r.modified = nil
    r.repeatRules = r.repeatRules.map(Rules.withoutWeekStart)
    let e = JSONEncoder()
    e.outputFormatting = .sortedKeys
    return String(decoding: (try? e.encode(r)) ?? Data(), as: UTF8.self)
  }

  private static func compare(_ model: AppModel, _ expected: [ReminderRecord], _ what: String, list: String = name) async {
    let now = await model.engine.snapshot(includeCompleted: true, blankPasswords: false).lists.first { $0.name == list }?.reminders ?? []
    let a = expected.map(plain).sorted(), b = now.map(plain).sorted()
    check(a == b, "\(what): all \(expected.count) match")
    if a != b {
      for x in a where !b.contains(x) { print("  expected", x) }
      for x in b where !a.contains(x) { print("  found   ", x) }
    }
  }

  private static var front: NSWindow? {
    var w = NSApp.windows.first { $0.isVisible && $0.attachedSheet != nil } ?? NSApp.windows.first { $0.isVisible }
    while let s = w?.attachedSheet { w = s }
    return w
  }

  /// Clicks a dialog's button by its name. Works without the window being in front.
  static func click(_ title: String) -> Bool {
    func find(_ v: NSView) -> NSButton? {
      if let b = v as? NSButton, b.title == title { return b }
      return v.subviews.lazy.compactMap(find).first
    }
    guard let b = front?.contentView.flatMap(find) else { return false }
    b.performClick(nil)
    return true
  }

  private static func pressReturn() {
    guard let w = front else { return }
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { w.sendEvent(e) }
    }
  }

  private static func snapshot(_ path: String) {
    guard let v = front?.contentView?.superview ?? front?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }
}
#endif
