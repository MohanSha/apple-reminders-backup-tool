import EventKit

/// Repeat rules as iCalendar RRULE text, and back.
enum Rules {
  private static let days = ["", "SU", "MO", "TU", "WE", "TH", "FR", "SA"]
  private static let frequencies = ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"]

  static func text(_ r: EKRecurrenceRule, weekStart: Bool = true) -> String {
    let utc = DateText.utc()
    var p = ["FREQ=" + frequencies[r.frequency.rawValue], "INTERVAL=\(r.interval)"]
    if let e = r.recurrenceEnd {
      if let d = e.endDate { p.append("UNTIL=" + utc.string(from: d)) } else { p.append("COUNT=\(e.occurrenceCount)") }
    }
    if let x = r.daysOfTheWeek, !x.isEmpty {
      let codes = x.map { ($0.weekNumber == 0 ? "" : "\($0.weekNumber)") + days[$0.dayOfTheWeek.rawValue] }
      p.append("BYDAY=" + codes.joined(separator: ","))
    }
    func add(_ key: String, _ v: [NSNumber]?) {
      if let v, !v.isEmpty { p.append(key + "=" + v.map(\.stringValue).joined(separator: ",")) }
    }
    add("BYMONTHDAY", r.daysOfTheMonth)
    add("BYMONTH", r.monthsOfTheYear)
    add("BYWEEKNO", r.weeksOfTheYear)
    add("BYYEARDAY", r.daysOfTheYear)
    add("BYSETPOS", r.setPositions)
    if weekStart, r.firstDayOfTheWeek > 0 { p.append("WKST=" + days[r.firstDayOfTheWeek]) }
    return p.joined(separator: ";")
  }

  static func withoutWeekStart(_ s: String) -> String {
    s.split(separator: ";").filter { !$0.hasPrefix("WKST=") }.joined(separator: ";")
  }

  static func parse(_ s: String) -> EKRecurrenceRule? {
    var p: [String: String] = [:]
    for part in s.split(separator: ";") {
      let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
      if kv.count == 2 { p[kv[0]] = kv[1] }
    }
    guard let f = frequencies.firstIndex(of: p["FREQ"] ?? ""), let frequency = EKRecurrenceFrequency(rawValue: f) else { return nil }
    func numbers(_ k: String) -> [NSNumber]? { p[k]?.split(separator: ",").compactMap { Int($0) }.map { NSNumber(value: $0) } }
    var week: [EKRecurrenceDayOfWeek]?
    if let b = p["BYDAY"] {
      var out: [EKRecurrenceDayOfWeek] = []
      for x in b.split(separator: ",") {
        guard let i = days.firstIndex(of: String(x.suffix(2))), let w = EKWeekday(rawValue: i) else { return nil }
        out.append(EKRecurrenceDayOfWeek(w, weekNumber: Int(x.dropLast(2)) ?? 0))
      }
      week = out
    }
    var end: EKRecurrenceEnd?
    if let u = p["UNTIL"] {
      guard let d = DateText.utc().date(from: u) else { return nil }
      end = EKRecurrenceEnd(end: d)
    } else if let c = p["COUNT"].flatMap({ Int($0) }) {
      end = EKRecurrenceEnd(occurrenceCount: c)
    }
    return EKRecurrenceRule(
      recurrenceWith: frequency, interval: max(1, Int(p["INTERVAL"] ?? "1") ?? 1), daysOfTheWeek: week,
      daysOfTheMonth: numbers("BYMONTHDAY"), monthsOfTheYear: numbers("BYMONTH"), weeksOfTheYear: numbers("BYWEEKNO"),
      daysOfTheYear: numbers("BYYEARDAY"), setPositions: numbers("BYSETPOS"), end: end)
  }
}
