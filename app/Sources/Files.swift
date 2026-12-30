import Foundation

struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

/// Everything that touches the backup folder. Reminders itself is only touched in Engine.
enum Files {
  // MARK: Reading

  static func isFolder(_ url: URL) -> Bool {
    var dir: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) && dir.boolValue
  }

  static func read(_ folder: URL) -> BackupDocument? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(Backup.jsonName)) else { return nil }
    return try? JSONDecoder().decode(BackupDocument.self, from: data)
  }

  /// Newest first. Folders already known are not read again.
  static func backups(in folder: URL, known: [Backup]) -> [Backup] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    let old = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return names
      .filter { $0.range(of: Backup.folderPattern, options: .regularExpression) != nil }
      .sorted(by: >)
      .compactMap { name in
        let url = folder.appendingPathComponent(name)
        if let b = old[url.path], FileManager.default.fileExists(atPath: url.appendingPathComponent(Backup.jsonName).path) { return b }
        return read(url).map { Backup(url: url, document: $0) }
      }
  }

  // MARK: Writing

  /// Builds the backup beside its final place, checks it, then gives it its real name.
  static func write(_ doc: BackupDocument, to folder: URL, now: Date = .now) throws -> Backup {
    let fm = FileManager.default
    guard isFolder(folder) else { throw Failure("The backup folder can’t be found. If it’s on an external drive, connect it and try again.") }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    var target = folder.appendingPathComponent(f.string(from: now))
    if fm.fileExists(atPath: target.path) {
      f.dateFormat = "yyyy-MM-dd-HHmmss"
      target = folder.appendingPathComponent(f.string(from: now))
    }
    let partial = folder.appendingPathComponent(".partial-" + UUID().uuidString.prefix(8))
    defer { try? fm.removeItem(at: partial) }
    let calendars = partial.appendingPathComponent(Backup.calendarFolder)
    try fm.createDirectory(at: calendars, withIntermediateDirectories: true)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(doc).write(to: partial.appendingPathComponent(Backup.jsonName))
    try csv(doc).write(to: partial.appendingPathComponent(Backup.csvName), atomically: true, encoding: .utf8)
    var used = Set<String>(), written = 0
    for list in doc.lists {
      let base = list.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
      var name = base, i = 2
      while !used.insert(name.lowercased()).inserted { name = "\(base) \(i)"; i += 1 }
      let file = calendars.appendingPathComponent(name + ".ics")
      try ics(list).write(to: file, atomically: true, encoding: .utf8)
      written += try String(contentsOf: file, encoding: .utf8).components(separatedBy: "BEGIN:VTODO").count - 1
    }
    let total = doc.lists.reduce(0) { $0 + $1.reminders.count }
    guard read(partial) == doc, written == total else { throw Failure("The new backup didn’t pass its check, so it wasn’t saved. Your earlier backups are unchanged.") }
    try fm.moveItem(at: partial, to: target)
    return Backup(url: target, document: doc)
  }

  /// A large drop usually means Reminders is still syncing.
  static func isMuchSmaller(_ open: Int, than before: Int) -> Bool { open * 100 < before * 80 }

  /// Permanently deletes the oldest backups. Only files this app makes are removed.
  static func prune(_ folder: URL, keep: Int) {
    let fm = FileManager.default
    for b in backups(in: folder, known: []).dropFirst(max(1, keep)) {
      let calendars = b.url.appendingPathComponent(Backup.calendarFolder)
      let ics = ((try? fm.contentsOfDirectory(atPath: calendars.path)) ?? []).filter { $0.hasSuffix(".ics") || $0 == ".DS_Store" }
      for f in ics { try? fm.removeItem(at: calendars.appendingPathComponent(f)) }
      for f in [Backup.jsonName, Backup.csvName, ".DS_Store"] { try? fm.removeItem(at: b.url.appendingPathComponent(f)) }
      rmdir(calendars.path)  // Fails, on purpose, if anything else is inside.
      rmdir(b.url.path)
    }
  }

  // MARK: Formats

  static func csv(_ doc: BackupDocument) -> String {
    func q(_ x: String) -> String { "\"" + x.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    let header = ["List", "Title", "Completed", "Due", "All day", "Time zone", "Repeat rule", "Priority", "Notes", "URL", "Location", "Alerts", "Start", "Completed on", "Created", "Modified", "ID"]
    var out = "\u{FEFF}" + header.joined(separator: ",") + "\r\n"
    for list in doc.lists {
      for r in list.reminders {
        var f = [list.name, r.title, r.completed ? "Yes" : "No", r.due ?? ""]
        f.append(r.dueAllDay.map { $0 ? "Yes" : "No" } ?? "")
        f += [r.dueTimeZone ?? "", r.repeatRules.joined(separator: " | "), String(r.priority)]
        f += [r.notes ?? "", r.url ?? "", r.location ?? "", r.alarms.map(alarmText).joined(separator: " | ")]
        f += [r.start ?? "", r.completedOn ?? "", r.created ?? "", r.modified ?? "", r.id]
        out += f.map(q).joined(separator: ",") + "\r\n"
      }
    }
    return out
  }

  private static func alarmText(_ a: AlarmRecord) -> String {
    var p: [String] = []
    if let x = a.at { p.append("at=\(x)") }
    if let x = a.latitude { p.append("latitude=\(x)") }
    if let x = a.location { p.append("location=\(x)") }
    if let x = a.longitude { p.append("longitude=\(x)") }
    if let x = a.offsetSeconds { p.append("offsetSeconds=\(x)") }
    if let x = a.radiusMeters { p.append("radiusMeters=\(x)") }
    if let x = a.trigger { p.append("trigger=\(x)") }
    return p.joined(separator: " ")
  }

  static func ics(_ list: ListRecord) -> String {
    let utc = DateText.utc(), iso = ISO8601DateFormatter()
    func esc(_ x: String) -> String {
      x.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
        .replacingOccurrences(of: "\r\n", with: "\\n").replacingOccurrences(of: "\n", with: "\\n")
    }
    func line(_ l: String) -> String {  // Folds at 75 bytes, as the format requires.
      var o = "", n = 0
      for c in l {
        let b = String(c).utf8.count
        if n + b > 73 { o += "\r\n "; n = 1 }
        o.append(c); n += b
      }
      return o + "\r\n"
    }
    func stamp(_ s: String?) -> String? { s.flatMap { iso.date(from: $0) }.map { utc.string(from: $0) } }
    func day(_ key: String, _ value: String, _ tz: String?) -> String {
      let t = value.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "")
      if !t.contains("T") { return "\(key);VALUE=DATE:\(t)" }
      return tz.map { "\(key);TZID=\($0):\(t)" } ?? "\(key):\(t)"
    }
    var o = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Reminders Backup//EN\r\n" + line("X-WR-CALNAME:" + esc(list.name))
    for r in list.reminders {
      o += "BEGIN:VTODO\r\n" + line("UID:" + r.id)
      o += "DTSTAMP:\(stamp(r.modified) ?? utc.string(from: .now))\r\n" + line("SUMMARY:" + esc(r.title))
      if let s = r.start ?? (r.repeatRules.isEmpty ? nil : r.due) { o += line(day("DTSTART", s, r.dueTimeZone)) }
      if let d = r.due { o += line(day("DUE", d, r.dueTimeZone)) }
      for x in r.repeatRules { o += line("RRULE:" + x) }
      if r.priority > 0 { o += "PRIORITY:\(r.priority)\r\n" }
      if let x = r.notes { o += line("DESCRIPTION:" + esc(x)) }
      if let x = r.url { o += line("URL:" + x) }
      o += r.completed ? "STATUS:COMPLETED\r\n" : "STATUS:NEEDS-ACTION\r\n"
      if let x = stamp(r.completedOn) { o += "COMPLETED:\(x)\r\n" }
      for a in r.alarms where a.location == nil {
        o += "BEGIN:VALARM\r\nACTION:DISPLAY\r\nDESCRIPTION:Reminder\r\n"
        if let x = stamp(a.at) { o += "TRIGGER;VALUE=DATE-TIME:\(x)" } else {
          let s = a.offsetSeconds ?? 0
          o += "TRIGGER:\(s < 0 ? "-" : "")PT\(Int(abs(s)))S"
        }
        o += "\r\nEND:VALARM\r\n"
      }
      o += "END:VTODO\r\n"
    }
    return o + "END:VCALENDAR\r\n"
  }
}
