// Exports the open reminders in every Apple Reminders list to JSON, CSV and .ics.
// Completed reminders are left out. Only reads Reminders.
//
//   swift scripts/export-reminders.swift          Write to backups/<date>/ with passwords blanked (safe to commit).
//   swift scripts/export-reminders.swift --full   Write to full-backups/<date>/ uncensored (ignored by git).
//
// Options:
//   --include-completed      Also export completed reminders.
//   --out /path/to/folder    Write somewhere else. An existing backup is never overwritten.
import EventKit
import Foundation

func die(_ m: String) -> Never { print("Error: " + m); exit(1) }
var full = false, includeCompleted = false, outPath: String?
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
  let a = args.removeFirst()
  switch a {
  case "--full": full = true
  case "--include-completed": includeCompleted = true
  case "--out": if args.isEmpty { die("--out needs a folder") }; outPath = args.removeFirst()
  default: die("unknown option \(a)")
  }
}
let today = DateFormatter(); today.locale = Locale(identifier: "en_US_POSIX"); today.dateFormat = "yyyy-MM-dd"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let out = outPath.map { URL(fileURLWithPath: $0) }
  ?? root.appendingPathComponent(full ? "full-backups" : "backups").appendingPathComponent(today.string(from: Date()))
if FileManager.default.fileExists(atPath: out.appendingPathComponent("reminders-backup.json").path) {
  die("a backup already exists in \(out.path). Move it or use --out.")
}

// Blanks the value on lines such as "Password: abc". Labels and everything else are kept.
// \p{Zs} also covers non-breaking spaces, which pasted notes often contain.
let secretLine = try NSRegularExpression(pattern: "(?im)\\b(pass ?word|passcode|passwd|pwd|pw|cvv|cvc|m?pin|tpin|secret|api[ _-]?key|token)\\b([\\p{Zs}\\t]*[:=][\\p{Zs}\\t]*)(\\S.*)$")
var redacted = 0
func clean(_ t: String?) -> String? {
  guard let t, !full else { return t }
  let r = NSRange(t.startIndex..., in: t)
  redacted += secretLine.numberOfMatches(in: t, range: r)
  return secretLine.stringByReplacingMatches(in: t, range: r, withTemplate: "$1$2[REDACTED]")
}

let s = EKEventStore(); let sem = DispatchSemaphore(value: 0)
var ok = false
s.requestFullAccessToReminders { g, _ in ok = g; sem.signal() }
sem.wait(); guard ok else { die("no access. Allow it in System Settings > Privacy & Security > Reminders, then run again.") }
let iso = ISO8601DateFormatter(); iso.timeZone = .current
let utc = DateFormatter(); utc.locale = Locale(identifier: "en_US_POSIX"); utc.timeZone = TimeZone(identifier: "UTC"); utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
let days = ["", "SU","MO","TU","WE","TH","FR","SA"]
func hex(_ c: CGColor?) -> String? {
  guard let c = c?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil), let k = c.components, k.count >= 3 else { return nil }
  return String(format: "#%02X%02X%02X", Int((k[0]*255).rounded()), Int((k[1]*255).rounded()), Int((k[2]*255).rounded()))
}
func comps(_ d: DateComponents?) -> (text: String, allDay: Bool, tz: String?)? {
  guard let d, let y = d.year, let m = d.month, let dd = d.day else { return nil }
  let day = String(format: "%04d-%02d-%02d", y, m, dd)
  guard let h = d.hour else { return (day, true, nil) }
  return (day + String(format: "T%02d:%02d:%02d", h, d.minute ?? 0, d.second ?? 0), false, d.timeZone?.identifier)
}
func rrule(_ r: EKRecurrenceRule) -> String {
  var p = ["FREQ=" + ["DAILY","WEEKLY","MONTHLY","YEARLY"][r.frequency.rawValue], "INTERVAL=\(r.interval)"]
  if let e = r.recurrenceEnd { if let d = e.endDate { p.append("UNTIL=" + utc.string(from: d)) } else { p.append("COUNT=\(e.occurrenceCount)") } }
  if let x = r.daysOfTheWeek, !x.isEmpty { p.append("BYDAY=" + x.map { ($0.weekNumber == 0 ? "" : "\($0.weekNumber)") + days[$0.dayOfTheWeek.rawValue] }.joined(separator: ",")) }
  func n(_ k: String, _ v: [NSNumber]?) { if let v, !v.isEmpty { p.append(k + "=" + v.map { $0.stringValue }.joined(separator: ",")) } }
  n("BYMONTHDAY", r.daysOfTheMonth); n("BYMONTH", r.monthsOfTheYear); n("BYWEEKNO", r.weeksOfTheYear); n("BYYEARDAY", r.daysOfTheYear); n("BYSETPOS", r.setPositions)
  if r.firstDayOfTheWeek > 0 { p.append("WKST=" + days[r.firstDayOfTheWeek]) }
  return p.joined(separator: ";")
}
func csv(_ x: String) -> String { "\"" + x.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
func esc(_ x: String) -> String { x.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\r\n", with: "\\n").replacingOccurrences(of: "\n", with: "\\n") }
func fold(_ l: String) -> String {
  var o = "", n = 0
  for c in l { let b = String(c).utf8.count; if n + b > 73 { o += "\r\n "; n = 1 }; o.append(c); n += b }
  return o + "\r\n"
}
func icsDate(_ k: String, _ d: DateComponents?) -> String? {
  guard let c = comps(d) else { return nil }
  let t = c.text.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "")
  return c.allDay ? "\(k);VALUE=DATE:\(t)" : (c.tz != nil ? "\(k);TZID=\(c.tz!):\(t)" : "\(k):\(t)")
}
let cals = s.calendars(for: .reminder)
var items: [EKReminder] = []
s.fetchReminders(matching: s.predicateForReminders(in: cals)) { items = $0 ?? []; sem.signal() }
sem.wait()
if !includeCompleted { items.removeAll { $0.isCompleted } }
let by = Dictionary(grouping: items) { $0.calendar.calendarIdentifier }
try FileManager.default.createDirectory(at: out.appendingPathComponent("calendar-files"), withIntermediateDirectories: true)
var lists: [[String: Any]] = []
var rows = "\u{FEFF}" + ["List","Title","Completed","Due","All day","Time zone","Repeat rule","Priority","Notes","URL","Location","Alerts","Start","Completed on","Created","Modified","ID"].joined(separator: ",") + "\r\n"
var used = Set<String>()
for c in cals {
  var arr: [[String: Any]] = []; let rs = by[c.calendarIdentifier] ?? []
  var ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Reminders Backup//EN\r\n" + fold("X-WR-CALNAME:" + esc(c.title))
  for r in rs {
    let title = clean(r.title) ?? "", notes = clean(r.notes)
    let due = comps(r.dueDateComponents), st = comps(r.startDateComponents)
    let rules = (r.recurrenceRules ?? []).map(rrule)
    var alarms: [[String: Any]] = []
    for a in r.alarms ?? [] {
      var d: [String: Any] = [:]
      if let x = a.absoluteDate { d["at"] = iso.string(from: x) } else if a.structuredLocation == nil { d["offsetSeconds"] = a.relativeOffset }
      if let l = a.structuredLocation {
        d["location"] = l.title ?? ""; d["radiusMeters"] = l.radius; d["trigger"] = a.proximity == .enter ? "arriving" : a.proximity == .leave ? "leaving" : "none"
        if let g = l.geoLocation { d["latitude"] = g.coordinate.latitude; d["longitude"] = g.coordinate.longitude }
      }
      alarms.append(d)
    }
    var j: [String: Any] = ["id": r.calendarItemIdentifier, "externalId": r.calendarItemExternalIdentifier ?? "", "title": title, "completed": r.isCompleted, "priority": r.priority, "repeatRules": rules, "alarms": alarms]
    if let x = due { j["due"] = x.text; j["dueAllDay"] = x.allDay; if let t = x.tz { j["dueTimeZone"] = t } }
    if let x = st { j["start"] = x.text }
    if let x = notes { j["notes"] = x }; if let x = r.url { j["url"] = x.absoluteString }; if let x = r.location { j["location"] = x }
    if let x = r.completionDate { j["completedOn"] = iso.string(from: x) }
    if let x = r.creationDate { j["created"] = iso.string(from: x) }; if let x = r.lastModifiedDate { j["modified"] = iso.string(from: x) }
    arr.append(j)
    let al = alarms.map { a in a.keys.sorted().map { "\($0)=\(a[$0]!)" }.joined(separator: " ") }.joined(separator: " | ")
    var f: [String] = [c.title, title, r.isCompleted ? "Yes" : "No", due?.text ?? ""]
    if let d = due { f.append(d.allDay ? "Yes" : "No") } else { f.append("") }
    f.append(due?.tz ?? ""); f.append(rules.joined(separator: " | ")); f.append(String(r.priority))
    f.append(notes ?? ""); f.append(r.url?.absoluteString ?? ""); f.append(r.location ?? ""); f.append(al); f.append(st?.text ?? "")
    for k in ["completedOn", "created", "modified"] { f.append((j[k] as? String) ?? "") }
    f.append(r.calendarItemIdentifier)
    rows += f.map(csv).joined(separator: ","); rows += "\r\n"
    ics += "BEGIN:VTODO\r\n" + fold("UID:" + r.calendarItemIdentifier) + "DTSTAMP:\(utc.string(from: r.lastModifiedDate ?? Date()))\r\n" + fold("SUMMARY:" + esc(title))
    if let x = icsDate("DTSTART", r.startDateComponents ?? (rules.isEmpty ? nil : r.dueDateComponents)) { ics += fold(x) }
    if let x = icsDate("DUE", r.dueDateComponents) { ics += fold(x) }
    for x in rules { ics += fold("RRULE:" + x) }
    if r.priority > 0 { ics += "PRIORITY:\(r.priority)\r\n" }
    if let x = notes { ics += fold("DESCRIPTION:" + esc(x)) }; if let x = r.url { ics += fold("URL:" + x.absoluteString) }
    if r.isCompleted { ics += "STATUS:COMPLETED\r\n"; if let x = r.completionDate { ics += "COMPLETED:\(utc.string(from: x))\r\n" } } else { ics += "STATUS:NEEDS-ACTION\r\n" }
    for a in r.alarms ?? [] where a.structuredLocation == nil {
      ics += "BEGIN:VALARM\r\nACTION:DISPLAY\r\nDESCRIPTION:Reminder\r\n" + (a.absoluteDate.map { "TRIGGER;VALUE=DATE-TIME:" + utc.string(from: $0) } ?? "TRIGGER:\(a.relativeOffset < 0 ? "-" : "")PT\(Int(abs(a.relativeOffset)))S") + "\r\nEND:VALARM\r\n"
    }
    ics += "END:VTODO\r\n"
  }
  ics += "END:VCALENDAR\r\n"
  let base = c.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-"); var name = base, i = 2
  while !used.insert(name.lowercased()).inserted { name = "\(base) \(i)"; i += 1 }
  try ics.write(to: out.appendingPathComponent("calendar-files/\(name).ics"), atomically: true, encoding: .utf8)
  lists.append(["name": c.title, "id": c.calendarIdentifier, "account": c.source.title, "color": hex(c.cgColor) ?? "", "reminders": arr])
}
let doc: [String: Any] = ["exportedAt": iso.string(from: Date()), "timeZone": TimeZone.current.identifier, "redactedValues": redacted, "includesCompleted": includeCompleted, "lists": lists]
try JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: out.appendingPathComponent("reminders-backup.json"))
try rows.write(to: out.appendingPathComponent("reminders-backup.csv"), atomically: true, encoding: .utf8)
print("Exported \(items.count) \(includeCompleted ? "" : "open ")reminders from \(cals.count) lists to \(out.path)")
print(full ? "Full copy: may contain passwords. Do not commit or share it." : "\(redacted) password values blanked.")
