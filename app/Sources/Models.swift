import Foundation
import SwiftUI

/// The JSON format shared with the scripts. See AGENTS.md before changing it.
struct BackupDocument: Codable, Equatable, Sendable {
  var exportedAt: String
  var timeZone: String
  var redactedValues: Int?
  var includesCompleted: Bool?
  var lists: [ListRecord]

  var openCount: Int { lists.reduce(0) { $0 + $1.openCount } }
  var completedCount: Int { lists.reduce(0) { $0 + $1.reminders.count - $1.openCount } }
}

struct ListRecord: Codable, Equatable, Identifiable, Sendable {
  var name: String
  var id: String
  var account: String
  var color: String
  var reminders: [ReminderRecord]

  var openCount: Int { reminders.reduce(0) { $0 + ($1.completed ? 0 : 1) } }
  var tint: Color { Color(hex: color) }
}

struct ReminderRecord: Codable, Equatable, Identifiable, Sendable {
  var id: String
  var externalId: String
  var title: String
  var completed: Bool
  var priority: Int
  var repeatRules: [String]
  var alarms: [AlarmRecord]
  var due: String?
  var dueAllDay: Bool?
  var dueTimeZone: String?
  var start: String?
  var notes: String?
  var url: String?
  var location: String?
  var completedOn: String?
  var created: String?
  var modified: String?
}

struct AlarmRecord: Codable, Equatable, Sendable {
  var at: String?
  var offsetSeconds: Double?
  var location: String?
  var latitude: Double?
  var longitude: Double?
  var radiusMeters: Double?
  var trigger: String?
}

/// One dated folder on disk.
struct Backup: Identifiable, Equatable, Sendable {
  let url: URL
  let document: BackupDocument
  let date: Date
  let openCount: Int
  var id: String { url.path }

  init(url: URL, document: BackupDocument) {
    self.url = url
    self.document = document
    date = ISO8601DateFormatter().date(from: document.exportedAt) ?? .distantPast
    openCount = document.openCount
  }

  static let folderPattern = "^[0-9]{4}-[0-9]{2}-[0-9]{2}(-[0-9]{6})?$"
  static let jsonName = "reminders-backup.json"
  static let csvName = "reminders-backup.csv"
  static let calendarFolder = "calendar-files"
}

/// What a restore would do to one list.
struct RestoreRow: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let color: String
  let toAdd: Int
  let present: Int
  let createsList: Bool
}

extension Color {
  init(hex: String) {
    let v = Int(hex.dropFirst(), radix: 16) ?? 0x8E8E93
    self.init(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
  }
}

extension ReminderRecord {
  var dueText: String? {
    guard let due, let parts = DateText.components(due, nil), let date = Calendar.current.date(from: parts) else { return nil }
    return date.formatted(date: .abbreviated, time: dueAllDay == false ? .shortened : .omitted)
  }

  /// A short description. Unusual rules fall back to their frequency.
  var repeatText: String? {
    guard let rule = repeatRules.first else { return nil }
    var parts: [String: String] = [:]
    for p in rule.split(separator: ";") {
      let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
      if kv.count == 2 { parts[kv[0]] = kv[1] }
    }
    let units = ["DAILY": "day", "WEEKLY": "week", "MONTHLY": "month", "YEARLY": "year"]
    guard let unit = units[parts["FREQ"] ?? ""] else { return "Repeats" }
    let n = Int(parts["INTERVAL"] ?? "1") ?? 1
    return n == 1 ? "Every \(unit)" : "Every \(n) \(unit)s"
  }

  var priorityText: String? {
    switch priority {
    case 1...4: "High priority"
    case 5: "Medium priority"
    case 6...9: "Low priority"
    default: nil
    }
  }
}

enum DateText {
  static func components(_ t: String, _ tz: String?) -> DateComponents? {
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

  static func text(_ d: DateComponents?) -> String? {
    guard let d, let y = d.year, let m = d.month, let dd = d.day else { return nil }
    let day = String(format: "%04d-%02d-%02d", y, m, dd)
    guard let h = d.hour else { return day }
    return day + String(format: "T%02d:%02d:%02d", h, d.minute ?? 0, d.second ?? 0)
  }

  static func utc() -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    return f
  }
}
