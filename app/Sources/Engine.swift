@preconcurrency import EventKit

/// The only code that talks to Reminders. Backing up reads; restoring only adds.
actor Engine {
  private let store = EKEventStore()

  func requestAccess() async -> Bool {
    (try? await store.requestFullAccessToReminders()) ?? false
  }

  private func fetch(_ calendars: [EKCalendar]) async -> [EKReminder] {
    guard !calendars.isEmpty else { return [] }
    let predicate = store.predicateForReminders(in: calendars)
    return await withCheckedContinuation { c in
      store.fetchReminders(matching: predicate) { c.resume(returning: $0 ?? []) }
    }
  }

  // MARK: Backup

  func snapshot(includeCompleted: Bool, blankPasswords: Bool) async -> BackupDocument {
    store.reset()
    let iso = ISO8601DateFormatter()
    iso.timeZone = .current
    let calendars = store.calendars(for: .reminder)
    let all = await fetch(calendars).filter { includeCompleted || !$0.isCompleted }
    let byList = Dictionary(grouping: all) { $0.calendar.calendarIdentifier }
    var blanked = 0
    func clean(_ t: String?) -> String? {
      guard let t, blankPasswords else { return t }
      let (text, n) = Self.blank(t)
      blanked += n
      return text
    }
    let lists = calendars.map { c in
      ListRecord(
        name: c.title, id: c.calendarIdentifier, account: c.source.title, color: Self.hex(c.cgColor),
        reminders: (byList[c.calendarIdentifier] ?? []).map { r in
          let due = DateText.text(r.dueDateComponents)
          return ReminderRecord(
            id: r.calendarItemIdentifier, externalId: r.calendarItemExternalIdentifier ?? "",
            title: clean(r.title) ?? "", completed: r.isCompleted, priority: r.priority,
            repeatRules: (r.recurrenceRules ?? []).map { Rules.text($0) },
            alarms: (r.alarms ?? []).map { Self.record($0, iso) },
            due: due, dueAllDay: due.map { !$0.contains("T") },
            dueTimeZone: r.dueDateComponents?.hour == nil ? nil : r.dueDateComponents?.timeZone?.identifier,
            start: DateText.text(r.startDateComponents), notes: clean(r.notes), url: r.url?.absoluteString, location: r.location,
            completedOn: r.completionDate.map(iso.string), created: r.creationDate.map(iso.string),
            modified: r.lastModifiedDate.map(iso.string))
        })
    }
    return BackupDocument(
      exportedAt: iso.string(from: .now), timeZone: TimeZone.current.identifier,
      redactedValues: blanked, includesCompleted: includeCompleted, lists: lists)
  }

  /// Blanks the value on lines such as "Password: abc". \p{Zs} covers non-breaking spaces from pasted notes.
  static func blank(_ t: String) -> (String, Int) {
    let pattern = "(?im)\\b(pass ?word|passcode|passwd|pwd|pw|cvv|cvc|m?pin|tpin|secret|api[ _-]?key|token)\\b([\\p{Zs}\\t]*[:=][\\p{Zs}\\t]*)(\\S.*)$"
    guard let re = try? NSRegularExpression(pattern: pattern) else { return (t, 0) }
    let range = NSRange(t.startIndex..., in: t)
    return (re.stringByReplacingMatches(in: t, range: range, withTemplate: "$1$2[REDACTED]"), re.numberOfMatches(in: t, range: range))
  }

  private static func hex(_ c: CGColor?) -> String {
    guard let c = c?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
      let k = c.components, k.count >= 3 else { return "" }
    let v = k.prefix(3).map { min(255, max(0, Int(($0 * 255).rounded()))) }
    return String(format: "#%02X%02X%02X", v[0], v[1], v[2])
  }

  private static func record(_ a: EKAlarm, _ iso: ISO8601DateFormatter) -> AlarmRecord {
    var r = AlarmRecord()
    if let l = a.structuredLocation {
      r.location = l.title ?? ""
      r.radiusMeters = l.radius
      r.trigger = a.proximity == .enter ? "arriving" : a.proximity == .leave ? "leaving" : "none"
      r.latitude = l.geoLocation?.coordinate.latitude
      r.longitude = l.geoLocation?.coordinate.longitude
    }
    if let d = a.absoluteDate { r.at = iso.string(from: d) } else if a.structuredLocation == nil { r.offsetSeconds = a.relativeOffset }
    return r
  }

  // MARK: Restore

  private struct Plan {
    let list: ListRecord
    let name: String
    let target: EKCalendar?
    let items: [EKReminder]
    let present: Int
  }

  func preview(_ doc: BackupDocument, separate: Bool, openOnly: Bool) async throws -> [RestoreRow] {
    try await plan(doc, only: nil, separate: separate, openOnly: openOnly).map {
      RestoreRow(id: $0.list.id, name: $0.name, color: $0.list.color, toAdd: $0.items.count, present: $0.present, createsList: $0.target == nil)
    }
  }

  /// Adds what is missing. Never edits or deletes. Returns how many were added.
  func restore(_ doc: BackupDocument, only: Set<String>, separate: Bool, openOnly: Bool) async throws -> Int {
    try save(await plan(doc, only: only, separate: separate, openOnly: openOnly))
  }

  /// Adds one reminder back to its list. False if it's already in Reminders.
  func restore(_ reminder: ReminderRecord, in list: ListRecord, from doc: BackupDocument) async throws -> Bool {
    try save(await plan(doc, only: [list.id], separate: false, openOnly: false, reminder: reminder.id)) == 1
  }

  private func save(_ plans: [Plan]) throws -> Int {
    var saved = 0
    do {
      for p in plans where !p.items.isEmpty {
        let calendar = try p.target ?? makeList(p)
        for batch in stride(from: 0, to: p.items.count, by: 100).map({ p.items[$0..<min($0 + 100, p.items.count)] }) {
          for r in batch {
            r.calendar = calendar
            try store.save(r, commit: false)
          }
          try store.commit()
          saved += batch.count
        }
      }
    } catch {
      store.reset()
      throw Failure("\(saved) reminders were added before a problem stopped the restore: \(error.localizedDescription) You can restore again; reminders already added are skipped.")
    }
    return saved
  }

  private func makeList(_ p: Plan) throws -> EKCalendar {
    let c = EKCalendar(for: .reminder, eventStore: store)
    c.title = p.name
    if let v = Int(p.list.color.dropFirst(), radix: 16) {
      c.cgColor = CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
    }
    let sources = store.calendars(for: .reminder).compactMap(\.source)
    guard let source = sources.first(where: { $0.title == p.list.account }) ?? store.defaultCalendarForNewReminders()?.source else {
      throw Failure("No Reminders account was found.")
    }
    c.source = source
    try store.saveCalendar(c, commit: true)
    return c
  }

  private func plan(_ doc: BackupDocument, only: Set<String>?, separate: Bool, openOnly: Bool, reminder: String? = nil) async throws -> [Plan] {
    store.reset()
    let calendars = store.calendars(for: .reminder)
    let existing = await fetch(calendars)
    let ids = Set(existing.map(\.calendarItemIdentifier))
    let byList = Dictionary(grouping: existing) { $0.calendar.calendarIdentifier }
    func signature(_ title: String, _ due: String?, _ done: Bool, _ notes: String?) -> String {
      [title, due ?? "", done ? "1" : "0", notes ?? ""].joined(separator: "\u{1F}")
    }
    var claimed = Set<String>(), plans: [Plan] = []
    for list in doc.lists where only?.contains(list.id) ?? true {
      let name = separate ? list.name + " (Restored)" : list.name
      let target = calendars.first { !separate && $0.calendarIdentifier == list.id }
        ?? calendars.first { $0.title == name && !claimed.contains($0.calendarIdentifier) }
      if let target { claimed.insert(target.calendarIdentifier) }
      let backupIDs = Set(list.reminders.map(\.id))
      // Counted, so genuine duplicates in the backup are all restored.
      var here: [String: Int] = [:]
      for r in byList[target?.calendarIdentifier ?? ""] ?? [] where separate || !backupIDs.contains(r.calendarItemIdentifier) {
        here[signature(r.title ?? "", DateText.text(r.dueDateComponents), r.isCompleted, r.notes), default: 0] += 1
      }
      var items: [EKReminder] = [], present = 0
      for r in list.reminders where !(openOnly && r.completed) {
        let s = signature(r.title, r.due, r.completed, r.notes)
        if !separate && ids.contains(r.id) { present += 1 } else if let n = here[s], n > 0 { here[s] = n - 1; present += 1 } else if reminder == nil || r.id == reminder {
          items.append(try build(r))
        }
      }
      plans.append(Plan(list: list, name: name, target: target, items: items, present: present))
    }
    return plans
  }

  /// Builds a reminder in memory, then reads it back and compares it with the backup.
  private func build(_ j: ReminderRecord) throws -> EKReminder {
    let r = EKReminder(eventStore: store), iso = ISO8601DateFormatter()
    r.title = j.title
    r.notes = j.notes
    r.location = j.location
    r.url = j.url.flatMap { URL(string: $0) }
    r.priority = j.priority
    if let d = j.due { r.dueDateComponents = DateText.components(d, j.dueTimeZone) }
    // Setting a due date also sets a start date, so set or clear the start afterwards.
    r.startDateComponents = j.start.flatMap { DateText.components($0, j.dueTimeZone) }
    if !j.completed {  // Completing a repeating reminder could make Reminders create the next one.
      for rule in j.repeatRules.compactMap(Rules.parse) { r.addRecurrenceRule(rule) }
    }
    for a in j.alarms { if let x = Self.alarm(a, iso) { r.addAlarm(x) } }
    if j.completed { if let d = j.completedOn.flatMap({ iso.date(from: $0) }) { r.completionDate = d } else { r.isCompleted = true } }

    let rules = (r.recurrenceRules ?? []).map { Rules.text($0, weekStart: false) }
    let same = DateText.text(r.dueDateComponents) == j.due && DateText.text(r.startDateComponents) == j.start
      && (r.notes ?? "") == (j.notes ?? "") && r.priority == j.priority && r.isCompleted == j.completed
      && (r.alarms ?? []).count == j.alarms.count && (j.completed || rules == j.repeatRules.map(Rules.withoutWeekStart))
    guard same else { throw Failure("“\(j.title)” can’t be restored exactly as it was backed up, so nothing was changed.") }
    return r
  }

  private static func alarm(_ a: AlarmRecord, _ iso: ISO8601DateFormatter) -> EKAlarm? {
    if let title = a.location {
      let al = EKAlarm(), l = EKStructuredLocation(title: title)
      if let la = a.latitude, let lo = a.longitude { l.geoLocation = CLLocation(latitude: la, longitude: lo) }
      l.radius = a.radiusMeters ?? 0
      al.structuredLocation = l
      al.proximity = a.trigger == "arriving" ? .enter : a.trigger == "leaving" ? .leave : .none
      return al
    }
    if let t = a.at { return iso.date(from: t).map { EKAlarm(absoluteDate: $0) } }
    return a.offsetSeconds.map { EKAlarm(relativeOffset: $0) }
  }
}
