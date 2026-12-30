// Restores Apple Reminders from a backup made by backup.sh or export-reminders.swift.
//
//   swift scripts/restore-reminders.swift --from /path/to/folder           Preview only. Changes nothing.
//   swift scripts/restore-reminders.swift --from /path/to/folder --apply   Restore. Asks you to type RESTORE first.
//
// The folder can be one backup, or the folder that holds them all (the newest is used).
//
// Options (work with preview and --apply):
//   --list "Name"            Only this list. Repeat for more lists.
//   --open-only              Skip completed reminders.
//   --suffix " (Restored)"   Restore into separate lists with this added to the name.
//   --file /path/to.json     Use this backup file instead of --from.
//
// It only ever adds: existing reminders are never edited or deleted, and ones
// already present are skipped, so it is safe to run again after an interruption.
import EventKit
import Foundation

func die(_ m: String) -> Never { print("Error: " + m); exit(1) }

// MARK: Options
var apply = false, openOnly = false, suffix = "", only: [String] = []
var file = "", folder = ""
var args = Array(CommandLine.arguments.dropFirst())
func value(_ o: String) -> String { if args.isEmpty { die("\(o) needs a value") }; return args.removeFirst() }
while !args.isEmpty {
  let a = args.removeFirst()
  switch a {
  case "--apply": apply = true
  case "--open-only": openOnly = true
  case "--suffix": suffix = value(a)
  case "--list": only.append(value(a))
  case "--file": file = value(a)
  case "--from": folder = value(a)
  default: die("unknown option \(a)")
  }
}

// MARK: Read backup
if file.isEmpty {
  if folder.isEmpty { die("say which backup to use, for example --from ~/Backups/Reminders") }
  let base = URL(fileURLWithPath: folder), json = "reminders-backup.json"
  // Backup folders are named by date, so the last one in name order is the newest.
  let dated = ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [])
    .filter { $0.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}(-[0-9]{6})?$", options: .regularExpression) != nil }.sorted()
  let candidates = [base.appendingPathComponent(json)] + dated.reversed().map { base.appendingPathComponent($0).appendingPathComponent(json) }
  guard let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { die("no backup found in \(folder)") }
  file = found.path
}
print("Backup: \(file)\n")
typealias Obj = [String: Any]
guard let data = FileManager.default.contents(atPath: file) else { die("cannot read \(file)") }
guard let doc = (try? JSONSerialization.jsonObject(with: data)) as? Obj, var lists = doc["lists"] as? [Obj] else { die("not a valid backup file") }
func str(_ o: Obj, _ k: String) -> String { o[k] as? String ?? "" }
for n in only where !lists.contains(where: { str($0, "name") == n }) { die("no list named \"\(n)\" in the backup") }
if !only.isEmpty { lists = lists.filter { only.contains(str($0, "name")) } }

// MARK: Conversions
let iso = ISO8601DateFormatter()
let utc = DateFormatter()
utc.locale = Locale(identifier: "en_US_POSIX"); utc.timeZone = TimeZone(identifier: "UTC"); utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
let dayCodes = ["", "SU", "MO", "TU", "WE", "TH", "FR", "SA"]
let freqs = ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"]

func components(_ t: String, _ tz: String?) -> DateComponents? {
  let n = t.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
  guard n.count == 3 || n.count == 6 else { return nil }
  var d = DateComponents()
  d.calendar = Calendar(identifier: .gregorian)
  d.year = n[0]; d.month = n[1]; d.day = n[2]
  if n.count == 6 {
    d.hour = n[3]; d.minute = n[4]; d.second = n[5]
    if let tz { d.timeZone = TimeZone(identifier: tz) }
  }
  return d
}
func text(_ d: DateComponents?) -> String {
  guard let d, let y = d.year, let m = d.month, let dd = d.day else { return "" }
  let day = String(format: "%04d-%02d-%02d", y, m, dd)
  guard let h = d.hour else { return day }
  return day + String(format: "T%02d:%02d:%02d", h, d.minute ?? 0, d.second ?? 0)
}
func parseRule(_ s: String) -> EKRecurrenceRule? {
  var p: [String: String] = [:]
  for part in s.split(separator: ";") {
    let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
    if kv.count == 2 { p[kv[0]] = kv[1] }
  }
  guard let f = freqs.firstIndex(of: p["FREQ"] ?? ""), let freq = EKRecurrenceFrequency(rawValue: f) else { return nil }
  func nums(_ k: String) -> [NSNumber]? { p[k]?.split(separator: ",").compactMap { Int($0) }.map { NSNumber(value: $0) } }
  var dow: [EKRecurrenceDayOfWeek]?
  if let b = p["BYDAY"] {
    dow = []
    for x in b.split(separator: ",") {
      guard let i = dayCodes.firstIndex(of: String(x.suffix(2))), let w = EKWeekday(rawValue: i) else { return nil }
      dow!.append(EKRecurrenceDayOfWeek(w, weekNumber: Int(x.dropLast(2)) ?? 0))
    }
  }
  var end: EKRecurrenceEnd?
  if let u = p["UNTIL"] { guard let d = utc.date(from: u) else { return nil }; end = EKRecurrenceEnd(end: d) }
  else if let c = p["COUNT"].flatMap({ Int($0) }) { end = EKRecurrenceEnd(occurrenceCount: c) }
  return EKRecurrenceRule(recurrenceWith: freq, interval: max(1, Int(p["INTERVAL"] ?? "1") ?? 1), daysOfTheWeek: dow,
    daysOfTheMonth: nums("BYMONTHDAY"), monthsOfTheYear: nums("BYMONTH"), weeksOfTheYear: nums("BYWEEKNO"),
    daysOfTheYear: nums("BYYEARDAY"), setPositions: nums("BYSETPOS"), end: end)
}
// Same format as the backup, minus WKST: macOS does not let apps set the week start.
func ruleText(_ r: EKRecurrenceRule) -> String {
  var p = ["FREQ=" + freqs[r.frequency.rawValue], "INTERVAL=\(r.interval)"]
  if let e = r.recurrenceEnd { p.append(e.endDate.map { "UNTIL=" + utc.string(from: $0) } ?? "COUNT=\(e.occurrenceCount)") }
  if let x = r.daysOfTheWeek, !x.isEmpty {
    p.append("BYDAY=" + x.map { ($0.weekNumber == 0 ? "" : "\($0.weekNumber)") + dayCodes[$0.dayOfTheWeek.rawValue] }.joined(separator: ","))
  }
  func n(_ k: String, _ v: [NSNumber]?) { if let v, !v.isEmpty { p.append(k + "=" + v.map { $0.stringValue }.joined(separator: ",")) } }
  n("BYMONTHDAY", r.daysOfTheMonth); n("BYMONTH", r.monthsOfTheYear); n("BYWEEKNO", r.weeksOfTheYear)
  n("BYYEARDAY", r.daysOfTheYear); n("BYSETPOS", r.setPositions)
  return p.joined(separator: ";")
}
func withoutWeekStart(_ s: String) -> String { s.split(separator: ";").filter { !$0.hasPrefix("WKST=") }.joined(separator: ";") }
func parseAlarm(_ a: Obj) -> EKAlarm? {
  if a["location"] != nil {
    let al = EKAlarm(), loc = EKStructuredLocation(title: str(a, "location"))
    if let la = a["latitude"] as? Double, let lo = a["longitude"] as? Double { loc.geoLocation = CLLocation(latitude: la, longitude: lo) }
    loc.radius = a["radiusMeters"] as? Double ?? 0
    al.structuredLocation = loc
    al.proximity = str(a, "trigger") == "arriving" ? .enter : str(a, "trigger") == "leaving" ? .leave : .none
    return al
  }
  if let t = a["at"] as? String { return iso.date(from: t).map { EKAlarm(absoluteDate: $0) } }
  return (a["offsetSeconds"] as? Double).map { EKAlarm(relativeOffset: $0) }
}
func color(_ h: String) -> CGColor? {
  guard h.count == 7, let v = Int(h.dropFirst(), radix: 16) else { return nil }
  return CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
}

// MARK: Read what is in Reminders now
let store = EKEventStore(), sem = DispatchSemaphore(value: 0)
var granted = false
store.requestFullAccessToReminders { ok, _ in granted = ok; sem.signal() }
sem.wait()
if !granted { die("no access. Allow it in System Settings > Privacy & Security > Reminders, then run again.") }
var calendars = store.calendars(for: .reminder)
var existing: [EKReminder] = []
store.fetchReminders(matching: store.predicateForReminders(in: calendars)) { existing = $0 ?? []; sem.signal() }
sem.wait()
let existingIDs = Set(existing.map { $0.calendarItemIdentifier })
func signature(_ title: String, _ due: String, _ done: Bool, _ notes: String) -> String { [title, due, done ? "1" : "0", notes].joined(separator: "\u{1F}") }

// MARK: Build a reminder in memory (nothing is stored until save + commit)
var problems: [String] = [], droppedRules = 0
func build(_ j: Obj) -> EKReminder {
  let r = EKReminder(eventStore: store), title = str(j, "title")
  func problem(_ m: String) { problems.append("\(title): \(m)") }
  let done = j["completed"] as? Bool ?? false
  r.title = title
  r.notes = j["notes"] as? String
  r.location = j["location"] as? String
  r.url = (j["url"] as? String).flatMap { URL(string: $0) }
  r.priority = j["priority"] as? Int ?? 0
  let tz = j["dueTimeZone"] as? String
  if let s = j["due"] as? String { r.dueDateComponents = components(s, tz) }
  // Setting a due date also sets a start date, so set or clear the start afterwards.
  r.startDateComponents = (j["start"] as? String).flatMap { components($0, tz) }
  let rules = j["repeatRules"] as? [String] ?? []
  if done {
    // A completed reminder with a repeat rule could make Reminders create a new one.
    droppedRules += rules.isEmpty ? 0 : 1
  } else {
    for s in rules {
      if let x = parseRule(s) { r.addRecurrenceRule(x) } else { problem("cannot read repeat rule \(s)") }
    }
    if (r.recurrenceRules ?? []).map(ruleText) != rules.map(withoutWeekStart) { problem("repeat rule differs from backup") }
  }
  let alarms = j["alarms"] as? [Obj] ?? []
  for a in alarms { if let x = parseAlarm(a) { r.addAlarm(x) } else { problem("cannot read alert \(a)") } }
  if done { if let d = iso.date(from: str(j, "completedOn")) { r.completionDate = d } else { r.isCompleted = true } }
  // Read everything back and compare with the backup.
  if text(r.dueDateComponents) != str(j, "due") { problem("due date differs from backup") }
  if text(r.startDateComponents) != str(j, "start") { problem("start date differs from backup") }
  if (r.notes ?? "") != str(j, "notes") { problem("notes differ from backup") }
  if r.priority != j["priority"] as? Int ?? 0 { problem("priority differs from backup") }
  if r.isCompleted != done { problem("completed state differs from backup") }
  if (r.alarms ?? []).count != alarms.count { problem("alert count differs from backup") }
  return r
}

// MARK: Plan
struct Plan { let list: Obj; let name: String; let target: EKCalendar?; let items: [EKReminder] }
var plans: [Plan] = [], claimed = Set<String>()
var total = 0, skipped = 0
for l in lists {
  let name = str(l, "name") + suffix
  let target = calendars.first { suffix.isEmpty && $0.calendarIdentifier == str(l, "id") }
    ?? calendars.first { $0.title == name && !claimed.contains($0.calendarIdentifier) }
  if let target { claimed.insert(target.calendarIdentifier) }
  // Counted, so genuine duplicates in the backup are all restored.
  var present: [String: Int] = [:]
  for r in existing where target != nil && r.calendar.calendarIdentifier == target!.calendarIdentifier {
    if suffix.isEmpty && (l["reminders"] as? [Obj] ?? []).contains(where: { str($0, "id") == r.calendarItemIdentifier }) { continue }
    present[signature(r.title ?? "", text(r.dueDateComponents), r.isCompleted, r.notes ?? ""), default: 0] += 1
  }
  var items: [EKReminder] = [], skip = 0
  for j in l["reminders"] as? [Obj] ?? [] {
    let done = j["completed"] as? Bool ?? false
    if openOnly && done { continue }
    let sig = signature(str(j, "title"), str(j, "due"), done, str(j, "notes"))
    if suffix.isEmpty && existingIDs.contains(str(j, "id")) { skip += 1; continue }
    if let c = present[sig], c > 0 { present[sig] = c - 1; skip += 1; continue }
    items.append(build(j))
  }
  print("\(name): \(items.count) to add, \(skip) already there\(target == nil ? ", list will be created" : "")")
  plans.append(Plan(list: l, name: name, target: target, items: items))
  total += items.count; skipped += skip
}
print("\nTotal: \(total) to add, \(skipped) already there, \(plans.filter { $0.target == nil }.count) lists to create")
if droppedRules > 0 { print("\(droppedRules) completed reminders will be added without their repeat rule, so they don't start repeating again.") }
print(problems.isEmpty ? "Check against backup: OK" : "Check against backup: \(problems.count) problems")
problems.prefix(20).forEach { print("  - " + $0) }

guard apply else { print("\nPreview only. Nothing was changed. Add --apply to restore."); exit(0) }
if !problems.isEmpty { die("not restoring because of the problems above") }
if total == 0 && !plans.contains(where: { $0.target == nil }) { print("Nothing to restore."); exit(0) }
print("\nType RESTORE to add these to Reminders: ", terminator: "")
fflush(stdout)
guard readLine() == "RESTORE" else { print("Cancelled. Nothing was changed."); exit(0) }

// MARK: Restore
var saved = 0
do {
  for p in plans {
    let cal: EKCalendar
    if let t = p.target { cal = t } else {
      cal = EKCalendar(for: .reminder, eventStore: store)
      cal.title = p.name
      if let c = color(str(p.list, "color")) { cal.cgColor = c }
      guard let src = calendars.first(where: { $0.source.title == str(p.list, "account") })?.source
        ?? store.defaultCalendarForNewReminders()?.source
        ?? store.sources.first(where: { $0.title == str(p.list, "account") }) else { die("no Reminders account found") }
      cal.source = src
      try store.saveCalendar(cal, commit: true)
      calendars.append(cal)
    }
    var pending = 0
    for r in p.items {
      r.calendar = cal
      try store.save(r, commit: false)
      pending += 1
      if pending == 100 { try store.commit(); saved += pending; pending = 0 }
    }
    if pending > 0 { try store.commit(); saved += pending }
    print("Restored \(p.name)")
  }
  print("\nDone. Added \(saved) reminders.")
} catch {
  print("\nStopped: \(error.localizedDescription)\n\(saved) reminders were added before this. Run it again to continue.")
  exit(1)
}
